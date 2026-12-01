import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show Language, Secrets;

import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/legacy_seed.dart';

/// The rescue's one `try/catch`: fixed native codes and stored values become
/// [LegacyRescueFailure]s here and nowhere else.
///
/// The stored seed values are parsed and checked here too, before a handle
/// exists. Only a BIP39 mnemonic is served: a value stored as raw bytes, a
/// different record shape, or one that does not derive the fingerprint it is
/// filed under refuses the whole reveal, so a list the screen shows is never
/// missing a wallet the previous install held.
final class LegacyRescueReader {
  static const _seedPrefix = 'seed_';

  final LegacyRescueTransport _transport;
  int? _preparation;

  @internal
  LegacyRescueReader(this._transport);

  Future<Result<LegacyInspection, LegacyRescueFailure>> inspect() =>
      _guard(_transport.inspect);

  Future<Result<LegacyPreparation, LegacyRescueFailure>> prepare() async {
    final result = await _guard(_transport.prepare);
    if (result case Ok(:final value)) {
      // A historical store with no seed has nothing to rescue, and an empty
      // inventory must never look like a completed preparation.
      if (value.seedCount <= 0) {
        return const Err(
          LegacyStoreUnavailableFailure(LegacyStoreProblem.inconsistent),
        );
      }
      _preparation = value.preparation;
    }
    return result;
  }

  /// Compares [pin] with the historical one and returns the phrases when it is
  /// accepted.
  ///
  /// [expectedCount] is the count `prepare` reported, readable and unreadable
  /// entries together: a store that now holds a different number of seeds is
  /// not the store the screen prepared, so nothing is returned.
  @useResult
  Future<Result<List<LegacySeed>, LegacyRescueFailure>> reveal(
    String pin, {
    required int expectedCount,
    required LegacySeedScope scope,
  }) async {
    if (expectedCount <= 0) {
      // No prepared inventory to reveal: an empty one is ambiguous, never a
      // successful reveal, so the native side is not even asked.
      return const Err(
        LegacyStoreUnavailableFailure(LegacyStoreProblem.inconsistent),
      );
    }
    final preparation = _preparation;
    if (preparation == null) {
      return const Err(LegacyRescueNotAuthorizedFailure());
    }
    final result = await _guard(() => _transport.reveal(pin, preparation));
    return switch (result) {
      Err(:final failure) => Err(failure),
      Ok(:final value) => switch (value.status) {
        LegacyRevealStatus.authorized => await _seeds(
          value,
          scope,
          expectedCount,
        ),
        LegacyRevealStatus.rejected => const Err(LegacyPinRejectedFailure()),
        LegacyRevealStatus.locked => Err(
          LegacyPinLockedFailure(value.retryAfter),
        ),
      },
    };
  }

  Future<Result<void, LegacyRescueFailure>> lock() async {
    final preparation = _preparation;
    if (preparation == null) {
      return const Err(LegacyRescueNotAuthorizedFailure());
    }
    final result = await _guard(() => _transport.lock(preparation));
    if (result case Ok()) _preparation = null;
    return result;
  }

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

  static Future<Result<List<LegacySeed>, LegacyRescueFailure>> _seeds(
    LegacyRevealReply reply,
    LegacySeedScope scope,
    int expectedCount,
  ) async {
    if (reply.length != expectedCount) {
      // The store is not the one that was prepared: retry, do not guess.
      return const Err(
        LegacyStoreUnavailableFailure(LegacyStoreProblem.changed),
      );
    }
    if (reply.unreadable.isNotEmpty) {
      // A seed the native read could not open is still a wallet the user held:
      // showing the others would present a partial backup as whole.
      return const Err(LegacySeedUnreadableFailure());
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

    final seeds = <LegacySeed>[];
    for (final entry in reply.seeds.entries) {
      final fingerprint = claim(entry.key);
      if (fingerprint == null) return const Err(LegacySeedUnreadableFailure());
      final seed = await _seed(fingerprint, entry.value, scope);
      if (seed == null) return const Err(LegacySeedUnreadableFailure());
      seeds.add(seed);
    }
    seeds.sort((a, b) => a.fingerprint.compareTo(b.fingerprint));
    return Ok(List.unmodifiable(seeds));
  }

  /// A phrase that could be served, or null when its stored value is not one
  /// this rescue may show.
  static Future<LegacySeed?> _seed(
    Fingerprint fingerprint,
    String value,
    LegacySeedScope scope,
  ) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(value);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;

    final words = _words(decoded);
    if (words == null) return null;
    final passphrase = decoded['passphrase'];
    if (passphrase != null && passphrase is! String) return null;
    if (!await _derives(fingerprint, words, passphrase as String?)) {
      return null;
    }

    return LegacySeed.legacy(
      fingerprint.hex,
      passphrase != null && passphrase.isNotEmpty,
      words,
      scope,
    );
  }

  /// The BIP39 words of one stored record, or null for any other shape.
  static List<String>? _words(Map<String, dynamic> json) {
    if (json['runtimeType'] != 'mnemonic') return null;
    final words = json['mnemonicWords'];
    if (words is! List || words.isEmpty) return null;
    final list = <String>[];
    for (final word in words) {
      if (word is! String || word.isEmpty) return null;
      list.add(word);
    }
    return list;
  }

  /// Whether the words, with the passphrase the previous install stored, derive
  /// the fingerprint they are filed under. Serving them otherwise would hand
  /// one wallet's keys as another's.
  ///
  /// The comparison is the package's generic one, so the seed is derived,
  /// compared and wiped inside another isolate. Words that are not a mnemonic
  /// are a refusal here, exactly like words that derive another fingerprint.
  static Future<bool> _derives(
    Fingerprint expected,
    List<String> words,
    String? passphrase,
  ) async => switch (await Secrets.matchesFingerprint(
    words: words,
    language: Language.english,
    passphrase: passphrase,
    expected: expected,
  )) {
    Ok(:final value) => value,
    Err() => false,
  };
}
