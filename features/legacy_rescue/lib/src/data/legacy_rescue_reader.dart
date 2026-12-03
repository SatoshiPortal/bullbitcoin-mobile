import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart'
    show InvalidMnemonicFailure, Language, Secrets;

import 'package:legacy_rescue/src/domain/legacy_seed_inventory.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';
import 'package:legacy_rescue/src/data/legacy_store_claim.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/legacy_seed.dart';

/// The rescue's one `try/catch`: fixed native codes and stored values become
/// [LegacyRescueFailure]s here and nowhere else.
///
/// The stored seed values are parsed and checked here too, before a handle
/// exists. Only a BIP39 mnemonic is served. A value stored as raw bytes, an
/// unknown record shape, or a `seed_` record that does not derive the
/// fingerprint it is filed under is counted as an unreadable wallet, so the
/// screen never presents a partial backup as whole and never withholds the
/// wallets it could read.
final class LegacyRescueReader {
  final LegacyRescueTransport _transport;
  int? _preparation;

  @internal
  LegacyRescueReader(this._transport);

  Future<Result<LegacyInspection, LegacyRescueFailure>> inspect() =>
      _guard(_transport.inspect);

  /// Records the current plugin through [claim] on a device no install has
  /// touched, and answers whether it did.
  Future<Result<bool, LegacyRescueFailure>> claim(LegacyStoreClaim claim) =>
      _guard(() async => await _transport.unclaimed() && await claim.record());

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
  Future<Result<LegacySeedInventory, LegacyRescueFailure>> reveal(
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

  /// The wallets of one accepted reply.
  ///
  /// A name that is not a wallet record means the channel is not this build's,
  /// and nothing of the reply is served. A `seed_` record is one wallet per
  /// fingerprint. The older shapes carry the phrase alone and the 5.0.0
  /// migration copied each into `seed_` records, so one already served there
  /// is the same card. Only the oldest wallet records can hold no phrase, for a
  /// watch-only wallet, and those are not missing wallets.
  static Future<Result<LegacySeedInventory, LegacyRescueFailure>> _seeds(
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
    final records = <(_Record, String)>[];
    for (final entry in reply.seeds.entries) {
      final record = _Record.tryParse(entry.key);
      if (record == null) return const Err(LegacySeedUnreadableFailure());
      records.add((record, entry.value));
    }
    final lost = <String>{};
    for (final name in reply.unreadable) {
      final record = _Record.tryParse(name);
      if (record == null) return const Err(LegacySeedUnreadableFailure());
      lost.add(record.fingerprint.hex);
    }

    final filed = <LegacySeed>[];
    final filedPhrases = <String>{};
    final older = <String, LegacySeed>{};
    for (final (record, value) in records) {
      switch (await _phrase(record, value)) {
        case _Unchecked():
          return const Err(
            LegacyStoreUnavailableFailure(LegacyStoreProblem.unreadable),
          );
        case _Absent():
          break;
        case _Unreadable():
          lost.add(record.fingerprint.hex);
        case _Phrase(:final words, :final hasPassphrase):
          final identity = words.join(' ');
          if (record.shape == _Shape.seed) {
            filedPhrases.add(identity);
            filed.add(
              LegacySeed.legacy(
                record.fingerprint.hex,
                hasPassphrase,
                words,
                scope,
              ),
            );
            continue;
          }
          final known = older[identity];
          older[identity] = LegacySeed.legacy(
            known?.fingerprint ?? record.fingerprint.hex,
            hasPassphrase || (known?.hasPassphrase ?? false),
            words,
            scope,
          );
      }
    }

    final seeds = [
      ...filed,
      for (final MapEntry(key: identity, value: seed) in older.entries)
        if (!filedPhrases.contains(identity)) seed,
    ]..sort((a, b) => a.fingerprint.compareTo(b.fingerprint));
    final served = {for (final seed in seeds) seed.fingerprint};
    final missing = lost.difference(served);
    if (seeds.isEmpty && missing.isEmpty && !reply.incomplete) {
      return const Err(
        LegacyStoreUnavailableFailure(LegacyStoreProblem.inconsistent),
      );
    }
    return Ok(
      LegacySeedInventory(
        seeds: List.unmodifiable(seeds),
        unreadableWallets: missing.length,
        mayMissWallets: reply.incomplete,
      ),
    );
  }

  /// What one stored record holds.
  ///
  /// A record filed as `seed_<fingerprint>` must derive that fingerprint:
  /// serving it otherwise would hand one wallet's keys as another's. The two
  /// older shapes were filed under a fingerprint taken without the passphrase,
  /// or under the wallet's own, so any valid mnemonic in them is served.
  static Future<_Stored> _phrase(_Record record, String value) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(value);
    } on FormatException {
      return const _Unreadable();
    }
    if (decoded is! Map<String, dynamic>) return const _Unreadable();

    if (record.shape == _Shape.seed) {
      final words = _words(decoded);
      if (words == null) return const _Unreadable();
      final passphrase = decoded['passphrase'];
      if (passphrase != null && passphrase is! String) {
        return const _Unreadable();
      }
      return switch (await _derivation(
        record.fingerprint,
        words,
        passphrase as String?,
      )) {
        _Derivation.unchecked => const _Unchecked(),
        _Derivation.invalid || _Derivation.other => const _Unreadable(),
        _Derivation.expected => _Phrase(
          words,
          passphrase != null && passphrase.isNotEmpty,
        ),
      };
    }

    final mnemonic = decoded['mnemonic'];
    if (mnemonic == null || (mnemonic is String && mnemonic.trim().isEmpty)) {
      return record.shape == _Shape.wallet
          ? const _Absent()
          : const _Unreadable();
    }
    if (mnemonic is! String) return const _Unreadable();
    final words = mnemonic.trim().split(RegExp(r'\s+'));
    return switch (await _derivation(record.fingerprint, words, null)) {
      _Derivation.unchecked => const _Unchecked(),
      _Derivation.invalid => const _Unreadable(),
      _Derivation.expected ||
      _Derivation.other => _Phrase(words, _hasHistoricalPassphrase(decoded)),
    };
  }

  static bool _hasHistoricalPassphrase(Map<String, dynamic> json) {
    final password = json['password'];
    if (password is String && password.isNotEmpty) return true;
    final passphrases = json['passphrases'];
    if (passphrases is! List) return false;
    for (final entry in passphrases) {
      if (entry is! Map) continue;
      final passphrase = entry['passphrase'];
      if (passphrase is String && passphrase.isNotEmpty) return true;
    }
    return false;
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

  /// What the words derive, with the passphrase the previous install stored.
  ///
  /// The comparison is the package's generic one, so the seed is derived,
  /// compared and wiped inside another isolate.
  static Future<_Derivation> _derivation(
    Fingerprint expected,
    List<String> words,
    String? passphrase,
  ) async => switch (await Secrets.matchesFingerprint(
    words: words,
    language: Language.english,
    passphrase: passphrase,
    expected: expected,
  )) {
    Ok(value: true) => _Derivation.expected,
    Ok(value: false) => _Derivation.other,
    Err(failure: InvalidMnemonicFailure()) => _Derivation.invalid,
    Err() => _Derivation.unchecked,
  };
}

/// [unchecked] is a check that did not run, which says nothing about the words.
enum _Derivation { expected, other, invalid, unchecked }

enum _Shape { seed, fingerprint, wallet }

/// One stored wallet record, by the name the previous install filed it under.
final class _Record {
  static final _seed = RegExp(r'^seed_([0-9a-f]{8})$');
  static final _fingerprint = RegExp(r'^([0-9a-fA-F]{8})$');
  static final _wallet = RegExp(r'^(?:tn::)?([0-9a-fA-F]{8})_[A-Za-z0-9]+$');

  final _Shape shape;
  final Fingerprint fingerprint;

  const _Record(this.shape, this.fingerprint);

  static _Record? tryParse(String name) {
    for (final (shape, pattern) in [
      (_Shape.seed, _seed),
      (_Shape.fingerprint, _fingerprint),
      (_Shape.wallet, _wallet),
    ]) {
      final hex = pattern.firstMatch(name)?.group(1);
      if (hex == null) continue;
      final fingerprint = Fingerprint.tryParse(hex.toLowerCase());
      return fingerprint == null ? null : _Record(shape, fingerprint);
    }
    return null;
  }
}

sealed class _Stored {
  const _Stored();
}

final class _Phrase extends _Stored {
  final List<String> words;
  final bool hasPassphrase;

  const _Phrase(this.words, this.hasPassphrase);
}

/// The record holds a wallet whose phrase could not be read.
final class _Unreadable extends _Stored {
  const _Unreadable();
}

/// The record holds no phrase.
final class _Absent extends _Stored {
  const _Absent();
}

/// The record could not be checked this time.
final class _Unchecked extends _Stored {
  const _Unchecked();
}
