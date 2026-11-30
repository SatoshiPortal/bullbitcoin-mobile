import 'dart:convert';
import 'dart:typed_data';

import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language;
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/src/crypto/crypto.dart' show FingerprintDeriver;
import 'package:secrets/src/data/legacy_rescue_transport.dart';
import 'package:secrets/src/domain/domain.dart';

/// The rescue's one `try/catch`: fixed native codes and stored values become
/// [LegacyRescueFailure]s here and nowhere else.
///
/// The stored seed values are parsed and checked here too, before a handle
/// exists: a value that is not a legacy seed record, or that does not derive
/// the fingerprint it is filed under, is reported as one unreadable entry. A
/// store-wide mismatch (another count, a duplicated fingerprint, a name that is
/// not a seed) still fails the whole read, so a partial inventory can never
/// look complete.
final class LegacyRescueRepository {
  static const _seedPrefix = 'seed_';

  final LegacyRescueTransport _transport;

  @internal
  LegacyRescueRepository(this._transport);

  Future<Result<LegacyInspection, LegacyRescueFailure>> inspect() =>
      _guard(_transport.inspect);

  Future<Result<LegacyPreparation, LegacyRescueFailure>> prepare() async {
    final result = await _guard(_transport.prepare);
    return switch (result) {
      // A historical store with no seed has nothing to rescue, and an empty
      // inventory must never look like a completed preparation.
      Ok(:final value) when value.seedCount <= 0 => const Err(
        LegacyStoreUnavailableFailure(LegacyStoreProblem.inconsistent),
      ),
      _ => result,
    };
  }

  @useResult
  Future<Result<LegacyAuthorization, LegacyRescueFailure>> authorize(
    String pin,
  ) async {
    // The caller decides whether an impossible guess should spend a counted
    // attempt; a store with no PIN authorizes on an empty submission.
    final result = await _guard(() => _transport.authorize(pin));
    return switch (result) {
      Err(:final failure) => Err(failure),
      Ok(:final value) => switch (value.status) {
        LegacyAuthorizationStatus.authorized => Ok(value),
        LegacyAuthorizationStatus.rejected => const Err(
          LegacyPinRejectedFailure(),
        ),
        LegacyAuthorizationStatus.locked => Err(
          LegacyPinLockedFailure(value.retryAfter),
        ),
      },
    };
  }

  /// The previous install's seed inventory, one entry per prepared seed.
  ///
  /// [expectedCount] is the count `prepare` reported, readable and unreadable
  /// entries together. A store that now holds a different number of seeds — or
  /// two names that resolve to the same fingerprint — is not the store the host
  /// prepared, so nothing is returned. A seed-named entry the native read could
  /// not open keeps its fingerprint as [UnreadableLegacySeed], so the wallets
  /// beside it are still served.
  @useResult
  Future<Result<List<LegacySeedEntry>, LegacyRescueFailure>> readSeeds(
    String grant,
    SessionScope scope,
    int expectedCount,
  ) async {
    if (expectedCount <= 0) {
      // No prepared inventory to read: an empty one is ambiguous, never a
      // successful read, so the native side is not even asked.
      return const Err(
        LegacyStoreUnavailableFailure(LegacyStoreProblem.inconsistent),
      );
    }
    final result = await _guard(() => _transport.readSeeds(grant));
    return switch (result) {
      Err(:final failure) => Err(failure),
      Ok(:final value) => _seeds(value, scope, expectedCount),
    };
  }

  Future<Result<void, LegacyRescueFailure>> lock() => _guard(_transport.lock);

  Future<Result<T, LegacyRescueFailure>> _guard<T>(
    Future<T> Function() body,
  ) async {
    try {
      return Ok(await body());
    } on LegacyRescueException catch (error) {
      return Err(_failure(error.code));
    } on Exception {
      // Anything else below the channel is a read that did not happen. The
      // type is not reported: a plugin error message is foreign text.
      return const Err(
        LegacyStoreUnavailableFailure(LegacyStoreProblem.unreadable),
      );
    }
  }

  static LegacyRescueFailure _failure(String code) => switch (code) {
    'denied' => const LegacyRescueNotAuthorizedFailure(),
    'throttle' => const LegacyRescueThrottleUnavailableFailure(),
    'locked' => const LegacyStoreUnavailableFailure(LegacyStoreProblem.locked),
    'changed' => const LegacyStoreUnavailableFailure(
      LegacyStoreProblem.changed,
    ),
    'inconsistent' => const LegacyStoreUnavailableFailure(
      LegacyStoreProblem.inconsistent,
    ),
    'unsupported' => const LegacyStoreUnavailableFailure(
      LegacyStoreProblem.unsupported,
    ),
    'unavailable' => const LegacyRescueUnavailableFailure(),
    _ => const LegacyStoreUnavailableFailure(LegacyStoreProblem.unreadable),
  };

  static Result<List<LegacySeedEntry>, LegacyRescueFailure> _seeds(
    LegacySeedInventory inventory,
    SessionScope scope,
    int expectedCount,
  ) {
    if (inventory.length != expectedCount) {
      // The store is not the one that was prepared: retry, do not guess.
      return const Err(
        LegacyStoreUnavailableFailure(LegacyStoreProblem.changed),
      );
    }
    final fingerprints = <String>{};
    // The native side returns seed entries only. A name that is not one, or a
    // fingerprint filed twice, is a channel that is not this build's: no part
    // of the reply is trusted.
    Fingerprint? claim(String name) {
      if (!name.startsWith(_seedPrefix)) return null;
      final fingerprint = Fingerprint.tryParse(
        name.substring(_seedPrefix.length),
      );
      if (fingerprint == null || !fingerprints.add(fingerprint.hex)) {
        return null;
      }
      return fingerprint;
    }

    final seeds = <LegacySeedEntry>[];
    for (final entry in inventory.seeds.entries) {
      final fingerprint = claim(entry.key);
      if (fingerprint == null) return const Err(LegacySeedUnreadableFailure());
      seeds.add(
        _seed(fingerprint, entry.value, scope) ??
            UnreadableLegacySeed(fingerprint.hex),
      );
    }
    for (final name in inventory.unreadable) {
      final fingerprint = claim(name);
      if (fingerprint == null) return const Err(LegacySeedUnreadableFailure());
      seeds.add(UnreadableLegacySeed(fingerprint.hex));
    }
    seeds.sort((a, b) => a.fingerprint.compareTo(b.fingerprint));
    return Ok(List.unmodifiable(seeds));
  }

  /// A seed that could be handed back exactly as it was stored, or null when
  /// its value is not something this rescue can serve.
  static LegacySeed? _seed(
    Fingerprint fingerprint,
    String value,
    SessionScope scope,
  ) {
    final Object? decoded;
    try {
      decoded = jsonDecode(value);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;

    final material = switch (decoded['runtimeType']) {
      'mnemonic' => _mnemonic(decoded),
      'bytes' => _bytes(decoded),
      _ => null,
    };
    if (material == null) return null;
    if (!_derives(fingerprint, material)) return null;

    return LegacySeed.legacy(
      fingerprint.hex,
      material is LegacyMnemonicMaterial
          ? LegacySeedKind.mnemonic
          : LegacySeedKind.bytes,
      material,
      scope,
    );
  }

  static LegacySeedMaterial? _mnemonic(Map<String, dynamic> json) {
    final words = json['mnemonicWords'];
    final passphrase = json['passphrase'];
    if (words is! List || words.isEmpty) return null;
    if (passphrase != null && passphrase is! String) return null;
    final list = <String>[];
    for (final word in words) {
      if (word is! String || word.isEmpty) return null;
      list.add(word);
    }
    return LegacyMnemonicMaterial(list, passphrase as String?);
  }

  static LegacySeedMaterial? _bytes(Map<String, dynamic> json) {
    final bytes = json['bytes'];
    if (bytes is! List || bytes.isEmpty) return null;
    final list = <int>[];
    for (final byte in bytes) {
      if (byte is! int || byte < 0 || byte > 255) return null;
      list.add(byte);
    }
    return LegacyBytesMaterial(list);
  }

  /// Whether [material] derives the fingerprint the previous install filed it
  /// under. Serving it otherwise would hand one wallet's keys as another's.
  static bool _derives(Fingerprint expected, LegacySeedMaterial material) {
    final deriver = FingerprintDeriver();
    Uint8List seed;
    try {
      seed = switch (material) {
        LegacyMnemonicMaterial(:final words, :final passphrase) => deriver.seed(
          words,
          passphrase: passphrase ?? '',
          language: Language.english,
        ),
        LegacyBytesMaterial(:final bytes) => Uint8List.fromList(bytes),
      };
    } on Exception {
      return false;
    } on ArgumentError {
      return false;
    }
    try {
      return deriver.fingerprint(seed) == expected;
    } on Exception {
      return false;
    } on ArgumentError {
      return false;
    } finally {
      seed.fillRange(0, seed.length, 0);
    }
  }
}
