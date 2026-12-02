import 'dart:async';
import 'dart:convert' show jsonEncode;
import 'dart:typed_data';

import 'package:bip32_keys/bip32_keys.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language, Mnemonic;
import 'package:convert/convert.dart' show hex;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_repository_impl.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/repositories/legacy_rescue_repository.dart';
import 'package:legacy_rescue/src/testing/legacy_rescue_fixture.dart';

/// The adapter is the boundary between the sealed package and this feature:
/// every case here is mapped, and nothing of the package leaks through.
void main() {
  const words = [
    'abandon', 'abandon', 'abandon', 'abandon', 'abandon', 'abandon', //
    'abandon', 'abandon', 'abandon', 'abandon', 'abandon', 'about',
  ];

  String fingerprintOfWords(List<String> words, {String passphrase = ''}) {
    final seed = Mnemonic.fromWords(
      words: words,
      language: Language.english,
      passphrase: passphrase,
    ).seed;
    return hex.encode(Bip32Keys.fromSeed(Uint8List.fromList(seed)).fingerprint);
  }

  String mnemonicValue(List<String> words, {String? passphrase}) => jsonEncode({
    'runtimeType': 'mnemonic',
    'mnemonicWords': words,
    'passphrase': ?passphrase,
  });

  FakeLegacyRescueTransport transport() => FakeLegacyRescueTransport();

  LegacyRescueRepositoryImpl adapterFor(FakeLegacyRescueTransport transport) =>
      LegacyRescueRepositoryImpl(
        open: ({cancellation}) =>
            openLegacyRescueForTest(transport, cancellation: cancellation),
      );

  LegacyRescueAdmission admissionOf(
    Result<LegacyRescueAdmission, LegacyRescueFailure> result,
  ) => result.fold(
    (value) => value,
    (failure) => fail('unexpected failure ${failure.runtimeType}'),
  );

  LegacyRescueFailure failureOf<T>(Result<T, LegacyRescueFailure> result) =>
      result.fold(
        (value) => fail('unexpected value ${value.runtimeType}'),
        (failure) => failure,
      );

  test(
    'a readable store is admitted with its count and PIN requirement',
    () async {
      final adapter = adapterFor(transport());
      addTearDown(adapter.close);

      final admission = admissionOf(await adapter.open());

      expect(admission, isA<LegacyRescueReady>());
      final ready = admission as LegacyRescueReady;
      expect(ready.pinRequired, isTrue);
      expect(ready.seedCount, 1);
      expect(ready.pinLockout, Duration.zero);
    },
  );

  test('a store with no readable secure store is terminal', () async {
    final fake = transport()
      ..inspection = const LegacyInspection(
        format: LegacyStoreFormat.empty,
        sourcePresent: false,
        priorStoreHint: true,
      );
    final adapter = adapterFor(fake);

    expect(admissionOf(await adapter.open()), isA<LegacyRescueBlocked>());
    expect(fake.calls, ['inspect'], reason: 'nothing is prepared');
  });

  test('a store holding two layouts is rescued as a whole', () async {
    final fake = transport()
      ..inspection = const LegacyInspection(
        format: LegacyStoreFormat.mixed,
        sourcePresent: true,
        priorStoreHint: false,
      );
    final adapter = adapterFor(fake);
    addTearDown(adapter.close);

    expect(admissionOf(await adapter.open()), isA<LegacyRescueReady>());
  });

  test('a store no key accounts for is terminal', () async {
    final fake = transport()
      ..inspection = const LegacyInspection(
        format: LegacyStoreFormat.unknown,
        sourcePresent: true,
        priorStoreHint: true,
      );
    final adapter = adapterFor(fake);

    expect(admissionOf(await adapter.open()), isA<LegacyRescueBlocked>());
  });

  test(
    'a store the normal flow owns is terminal here, not a fresh start',
    () async {
      final fake = transport()
        ..inspection = const LegacyInspection(
          format: LegacyStoreFormat.gcm,
          sourcePresent: true,
          priorStoreHint: true,
        );
      final adapter = adapterFor(fake);

      // Bootstrap only mounts this screen for a legacy candidate or a failure;
      // the adapter must still refuse to treat a modern store as nothing.
      expect(admissionOf(await adapter.open()), isA<LegacyRescueBlocked>());
    },
  );

  test(
    'an unreadable store is a typed failure, never a blocked store',
    () async {
      final fake = transport()..prepareFailureCode = 'unreadable';
      final adapter = adapterFor(fake);

      final failure = failureOf(await adapter.open());

      expect(failure, isA<LegacyRescueStoreUnreadableFailure>());
    },
  );

  test('a changed store is ambiguous, so no partial backup is shown', () async {
    final fake = transport()..prepareFailureCode = 'changed';
    final adapter = adapterFor(fake);

    expect(
      failureOf(await adapter.open()),
      isA<LegacyRescueStoreAmbiguousFailure>(),
    );
  });

  test('a decoding failure leaves the next queued operation usable', () async {
    final fake = transport()
      ..prepareDecodingError = RangeError('truncated channel reply');
    final adapter = adapterFor(fake);
    addTearDown(adapter.close);

    expect(
      failureOf(await adapter.open()),
      isA<LegacyRescueStoreUnreadableFailure>(),
    );

    fake.prepareDecodingError = null;
    expect(admissionOf(await adapter.open()), isA<LegacyRescueReady>());
    expect(fake.calls, ['inspect', 'prepare', 'inspect', 'prepare']);
  });

  test('an opener that throws becomes the bounded catch-all', () async {
    final adapter = LegacyRescueRepositoryImpl(
      open: ({cancellation}) async => throw Exception('bridge gone'),
    );

    expect(
      failureOf(await adapter.open()),
      isA<LegacyRescueUnexpectedFailure>(),
    );
  });

  test(
    'a reveal returns sealed handles, with the passphrase as a flag',
    () async {
      final withPassphrase = fingerprintOfWords(
        words,
        passphrase: 'correct horse',
      );
      final without = fingerprintOfWords(words);
      final fake = transport()
        ..seeds = {
          'seed_$withPassphrase': mnemonicValue(
            words,
            passphrase: 'correct horse',
          ),
          'seed_$without': mnemonicValue(words),
        }
        ..preparation = const LegacyPreparation(
          format: LegacyStoreFormat.esp,
          pinRequired: true,
          seedCount: 2,
          retryAfter: Duration.zero,
          preparation: 1,
        );
      final adapter = adapterFor(fake);
      addTearDown(adapter.close);
      admissionOf(await adapter.open());

      final phrases = (await adapter.reveal('1234')).fold(
        (value) => value.phrases,
        (failure) => fail('unexpected failure ${failure.runtimeType}'),
      );

      expect(phrases, hasLength(2));
      expect(fake.pins, ['1234']);
      expect(phrases.every((phrase) => phrase.isCurrent), isTrue);
      expect(
        phrases.where((phrase) => phrase.hasPassphrase),
        hasLength(1),
        reason: 'the passphrase is a requirement, never a value',
      );
    },
  );

  test(
    'a reveal before any admission is unavailable, not a wrong PIN',
    () async {
      final adapter = adapterFor(transport());

      final failure = failureOf(await adapter.reveal('1234'));

      expect(failure, isA<LegacyRescuePinUnavailableFailure>());
    },
  );

  test('a rejected PIN is mapped on the gate', () async {
    final fake = transport()..revealStatus = LegacyRevealStatus.rejected;
    final adapter = adapterFor(fake);
    addTearDown(adapter.close);
    admissionOf(await adapter.open());

    expect(
      failureOf(await adapter.reveal('9999')),
      isA<LegacyRescuePinRejectedFailure>(),
    );
  });

  test('a cooldown is reported in whole seconds, rounded up', () async {
    final fake = transport()
      ..revealStatus = LegacyRevealStatus.locked
      ..revealRetryAfter = const Duration(milliseconds: 1500);
    final adapter = adapterFor(fake);
    addTearDown(adapter.close);
    admissionOf(await adapter.open());

    expect(
      failureOf(await adapter.reveal('9999')),
      isA<LegacyRescuePinLockedFailure>().having(
        (failure) => failure.remainingSeconds,
        'remainingSeconds',
        2,
      ),
    );
  });

  test(
    'an attempt budget that cannot be read leaves the PIN unverified',
    () async {
      final fake = transport()..revealFailureCode = 'throttle';
      final adapter = adapterFor(fake);
      addTearDown(adapter.close);
      admissionOf(await adapter.open());

      expect(
        failureOf(await adapter.reveal('1234')),
        isA<LegacyRescuePinUnavailableFailure>(),
      );
    },
  );

  test(
    'a seed that is not a mnemonic is handed over as an unreadable wallet',
    () async {
      final good = fingerprintOfWords(words);
      final fake = transport()
        ..seeds = {
          'seed_$good': mnemonicValue(words),
          'seed_00112233': '{"runtimeType":"bytes"}',
        }
        ..preparation = const LegacyPreparation(
          format: LegacyStoreFormat.esp,
          pinRequired: true,
          seedCount: 2,
          retryAfter: Duration.zero,
          preparation: 1,
        );
      final adapter = adapterFor(fake);
      addTearDown(adapter.close);
      admissionOf(await adapter.open());

      final backup = switch (await adapter.reveal('1234')) {
        Ok(:final value) => value,
        Err(:final failure) => fail('unexpected ${failure.runtimeType}'),
      };

      expect(backup.phrases, hasLength(1));
      expect(backup.unreadableWallets, 1);
      expect(backup.isComplete, isFalse);
      expect(backup.allowsReinstall(phrasesShown: 1), isFalse);
    },
  );

  test('a store that changed since the admission is ambiguous', () async {
    final good = fingerprintOfWords(words);
    final fake = transport()..seeds = {'seed_$good': mnemonicValue(words)};
    final adapter = adapterFor(fake);
    addTearDown(adapter.close);
    admissionOf(await adapter.open());
    // The reveal no longer reads the inventory the admission prepared.
    fake.seeds = const {};

    expect(
      failureOf(await adapter.reveal('1234')),
      isA<LegacyRescueStoreAmbiguousFailure>(),
    );
  });

  test('a close ends the handles and is idempotent', () async {
    final good = fingerprintOfWords(words);
    final fake = transport()..seeds = {'seed_$good': mnemonicValue(words)};
    final adapter = adapterFor(fake);
    admissionOf(await adapter.open());
    final phrases = (await adapter.reveal('1234')).fold(
      (value) => value.phrases,
      (failure) => fail('unexpected failure ${failure.runtimeType}'),
    );
    expect(phrases.single.isCurrent, isTrue);

    expect((await adapter.close()).fold((_) => true, (_) => false), isTrue);
    await adapter.close();

    expect(phrases.single.isCurrent, isFalse, reason: 'the session ended');
    expect(fake.calls.where((call) => call == 'lock'), hasLength(1));
  });

  test('a reveal that settles after the close is dropped', () async {
    final pending = Completer<void>();
    final fake = transport()..pendingReveal = pending;
    final adapter = adapterFor(fake);
    admissionOf(await adapter.open());

    final revealing = adapter.reveal('1234');
    await adapter.close();
    pending.complete();

    expect(
      failureOf(await revealing),
      isA<LegacyRescuePinUnavailableFailure>(),
      reason: 'no phrase reaches a screen that ended its session',
    );
  });

  test('a second open replaces the previous session', () async {
    final fake = transport();
    final adapter = adapterFor(fake);
    admissionOf(await adapter.open());
    admissionOf(await adapter.open());

    expect(fake.calls.where((call) => call == 'lock'), hasLength(1));
  });

  test(
    'closing during an admission stops it before a session is kept',
    () async {
      final pending = Completer<void>();
      final fake = transport()..pendingPreparation = pending;
      final adapter = adapterFor(fake);

      final opening = adapter.open();
      await pumpEventQueue();
      final closing = adapter.close();
      pending.complete();

      expect(
        failureOf(await opening),
        isA<LegacyRescueStoreAmbiguousFailure>(),
      );
      await closing;

      expect(
        fake.calls.where((call) => call == 'lock'),
        isNotEmpty,
        reason: 'a prepared session is closed, never adopted',
      );
    },
  );
}
