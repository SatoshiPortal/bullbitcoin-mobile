import 'dart:async';
import 'dart:convert' show jsonEncode;
import 'dart:typed_data';

import 'package:bip32_keys/bip32_keys.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language, Mnemonic;
import 'package:convert/convert.dart' show hex;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:legacy_rescue/src/domain/legacy_seed_inventory.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/legacy_seed.dart';
import 'package:legacy_rescue/src/public/legacy_rescue.dart';
import 'package:legacy_rescue/src/testing/legacy_rescue_fixture.dart';

Future<LegacyRescue> _openPrepared(LegacyRescueTransport transport) async {
  return switch (await openLegacyRescueForTest(transport)) {
    Ok(value: LegacyStoreReadable(:final rescue)) => rescue,
    Ok() => fail('expected a readable legacy store'),
    Err(:final failure) => fail('unexpected failure ${failure.runtimeType}'),
  };
}

/// An engine holding the exact store stamp prepared by each opaque handle.
final class _StoreSessionTransport implements LegacyRescueTransport {
  String currentStamp;
  LegacyRevealReply currentReply;
  int nextPreparation = 0;
  final Map<int, String> preparedStamps = {};

  _StoreSessionTransport({
    required String stamp,
    required LegacyRevealReply reply,
  }) : currentStamp = stamp,
       currentReply = reply;

  void replace({required String stamp, required LegacyRevealReply reply}) {
    currentStamp = stamp;
    currentReply = reply;
  }

  @override
  Future<LegacyInspection> inspect() async => const LegacyInspection(
    format: LegacyStoreFormat.esp,
    sourcePresent: true,
    priorStoreHint: true,
  );

  @override
  Future<bool> unclaimed() async => false;

  @override
  Future<LegacyPreparation> prepare() async {
    final handle = ++nextPreparation;
    preparedStamps[handle] = currentStamp;
    return LegacyPreparation(
      format: LegacyStoreFormat.esp,
      pinRequired: false,
      seedCount: 1,
      retryAfter: Duration.zero,
      preparation: handle,
    );
  }

  @override
  Future<LegacyRevealReply> reveal(String pin, int preparation) async {
    final stamp = preparedStamps[preparation];
    if (stamp == null) throw const LegacyRescueException('denied');
    if (stamp != currentStamp) throw const LegacyRescueException('changed');
    return currentReply;
  }

  @override
  Future<void> lock(int preparation) async {
    if (preparedStamps.remove(preparation) == null) {
      throw const LegacyRescueException('denied');
    }
  }
}

/// One reveal: the historical PIN is compared, and the phrases are the only
/// thing that comes back. Nothing is readable without a submitted PIN.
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

  FakeLegacyRescueTransport transport() => FakeLegacyRescueTransport()
    ..inspection = const LegacyInspection(
      format: LegacyStoreFormat.esp,
      sourcePresent: true,
      priorStoreHint: true,
    )
    ..preparation = const LegacyPreparation(
      format: LegacyStoreFormat.esp,
      pinRequired: true,
      seedCount: 1,
      retryAfter: Duration.zero,
      preparation: 1,
    );

  Future<LegacyRescue> open(
    FakeLegacyRescueTransport transport, {
    Map<String, String>? seeds,
  }) async {
    if (seeds != null) transport.seeds = seeds;
    final result = await openLegacyRescueForTest(transport);
    return switch (result) {
      Ok(:final value) => (value as LegacyStoreReadable).rescue,
      Err(:final failure) => fail('unexpected failure ${failure.runtimeType}'),
    };
  }

  LegacyRescueFailure failureOf<T>(Result<T, LegacyRescueFailure> result) =>
      result.fold(
        (value) => fail('unexpected value ${value.runtimeType}'),
        (failure) => failure,
      );

  LegacySeedInventory inventoryOf(
    Result<LegacySeedInventory, LegacyRescueFailure> result,
  ) => result.fold(
    (value) => value,
    (failure) => fail('unexpected failure ${failure.runtimeType}'),
  );

  List<LegacySeed> seedsOf(
    Result<LegacySeedInventory, LegacyRescueFailure> result,
  ) => inventoryOf(result).seeds;

  test('a correct PIN reveals the phrases as live handles', () async {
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
      };
    final rescue = await open(fake);

    final seeds = seedsOf(await rescue.reveal('1234'));

    expect(fake.pins, ['1234']);
    expect(seeds, hasLength(2));
    // Deterministic order, whatever the store's iteration order was.
    expect(
      seeds.map((seed) => seed.fingerprint).toList(),
      [...seeds.map((seed) => seed.fingerprint)]..sort(),
    );
    expect(seeds.every((seed) => seed.isCurrent), isTrue);
    // The passphrase is reported as a requirement, never as a value.
    expect(
      seeds
          .singleWhere((seed) => seed.fingerprint == withPassphrase)
          .hasPassphrase,
      isTrue,
    );
    expect(
      seeds.singleWhere((seed) => seed.fingerprint == without).hasPassphrase,
      isFalse,
    );
    expect(rescue.state.retryAfter, Duration.zero);
  });

  test('a wrong PIN is rejected and hands out nothing', () async {
    final fake = transport()..revealStatus = LegacyRevealStatus.rejected;
    final rescue = await open(fake);

    final failure = failureOf(await rescue.reveal('9999'));

    expect(failure, isA<LegacyPinRejectedFailure>());
    expect(fake.pins, ['9999']);
  });

  test('a locked budget refuses and reports the wait', () async {
    final fake = transport()
      ..revealStatus = LegacyRevealStatus.locked
      ..revealRetryAfter = const Duration(seconds: 60);
    final rescue = await open(fake);

    final failure = failureOf(await rescue.reveal('1234'));

    expect(
      failure,
      isA<LegacyPinLockedFailure>().having(
        (f) => f.retryAfter,
        'retryAfter',
        const Duration(seconds: 60),
      ),
    );
    expect(rescue.state.retryAfter, const Duration(seconds: 60));
  });

  test('a success resets the cooldown the state reported', () async {
    final fake = transport()
      ..preparation = const LegacyPreparation(
        format: LegacyStoreFormat.esp,
        pinRequired: true,
        seedCount: 1,
        retryAfter: Duration(seconds: 30),
        preparation: 1,
      )
      ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
    final rescue = await open(fake);
    expect(rescue.state.retryAfter, const Duration(seconds: 30));

    seedsOf(await rescue.reveal('1234'));

    expect(rescue.state.retryAfter, Duration.zero);
  });

  test('an impossible guess is refused without spending an attempt', () async {
    final fake = transport();
    final rescue = await open(fake);

    expect(failureOf(await rescue.reveal('')), isA<LegacyPinRejectedFailure>());
    expect(
      failureOf(await rescue.reveal('x' * 129)),
      isA<LegacyPinRejectedFailure>(),
    );
    expect(fake.pins, isEmpty);
  });

  test('a store without a PIN reveals without a comparison', () async {
    final fake = transport()
      ..preparation = const LegacyPreparation(
        format: LegacyStoreFormat.esp,
        pinRequired: false,
        seedCount: 1,
        retryAfter: Duration.zero,
        preparation: 1,
      )
      ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
    final rescue = await open(fake);

    final seeds = seedsOf(await rescue.reveal(''));

    expect(seeds, hasLength(1));
    // The native side decided that, not a local shortcut.
    expect(fake.calls, contains('reveal'));
  });

  test('the throttle failing closed is its own retryable failure', () async {
    final fake = transport()..revealFailureCode = 'throttle';
    final rescue = await open(fake);

    expect(
      failureOf(await rescue.reveal('1234')),
      isA<LegacyRescueThrottleUnavailableFailure>(),
    );
  });

  test('close revokes the handles it handed out', () async {
    final fake = transport()
      ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
    final rescue = await open(fake);
    final seeds = seedsOf(await rescue.reveal('1234'));
    expect(seeds.single.isCurrent, isTrue);

    expect((await rescue.close()).fold((_) => true, (_) => false), isTrue);

    expect(seeds.single.isCurrent, isFalse);
    expect(
      failureOf(await rescue.reveal('1234')),
      isA<LegacyRescueNotAuthorizedFailure>(),
    );
    expect(fake.calls.where((call) => call == 'lock'), hasLength(1));

    // Idempotent: a second close does not call the engine again.
    expect((await rescue.close()).fold((_) => true, (_) => false), isTrue);
    expect(fake.calls.where((call) => call == 'lock'), hasLength(1));
    // Nothing reaches the native side after a close.
    expect(fake.pins, ['1234']);
  });

  test('concurrent closes share one native lock and outcome', () async {
    final fake = transport()
      ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
    final rescue = await open(fake);
    final gate = Completer<void>();
    fake.pendingLock = gate;

    final first = rescue.close();
    final second = rescue.close();
    gate.complete();

    final results = await Future.wait([first, second]);
    expect(
      results.every((result) => result.fold((_) => true, (_) => false)),
      isTrue,
    );
    expect(fake.calls.where((call) => call == 'lock'), hasLength(1));
  });

  test(
    'a close the engine refused is retried, never reported as done',
    () async {
      final fake = transport()
        ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
      final rescue = await open(fake);
      final seeds = seedsOf(await rescue.reveal('1234'));

      fake.lockFailureCode = 'unavailable';
      expect(
        failureOf(await rescue.close()),
        isA<LegacyRescueUnavailableFailure>(),
      );

      // The local revocation did not wait for the engine: no handle is current
      // and nothing new can be revealed, even though the session still exists.
      expect(seeds.single.isCurrent, isFalse);
      expect(
        failureOf(await rescue.reveal('1234')),
        isA<LegacyRescueNotAuthorizedFailure>(),
      );
      expect(fake.calls.where((call) => call == 'lock'), hasLength(1));

      // The retry reaches the engine again and only then is the close done.
      fake.lockFailureCode = null;
      expect((await rescue.close()).fold((_) => true, (_) => false), isTrue);
      expect(fake.calls.where((call) => call == 'lock'), hasLength(2));
      expect((await rescue.close()).fold((_) => true, (_) => false), isTrue);
      expect(fake.calls.where((call) => call == 'lock'), hasLength(2));
    },
  );

  test('a reveal that lands after a close is refused', () async {
    final fake = transport()
      ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
    final rescue = await open(fake);
    final gate = Completer<void>();
    fake.pendingReveal = gate;

    final pending = rescue.reveal('1234');
    final _ = await rescue.close();
    gate.complete();

    expect(failureOf(await pending), isA<LegacyRescueNotAuthorizedFailure>());
  });

  test('a superseded reveal cannot hand back the phrases it read', () async {
    final fake = transport()
      ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
    final rescue = await open(fake);
    final gate = Completer<void>();
    fake.pendingReveal = gate;

    final first = rescue.reveal('1234');
    final second = rescue.reveal('1234');
    gate.complete();

    // The newer call wins; the older one is dropped even though the engine
    // accepted it.
    expect(seedsOf(await second), hasLength(1));
    expect(failureOf(await first), isA<LegacyRescueNotAuthorizedFailure>());
  });

  test(
    'a value that is not a BIP39 mnemonic is a wallet that could not be read, '
    'never a phrase',
    () async {
      final fake = transport();
      final fingerprint = fingerprintOfWords(words);

      for (final value in [
        'not json',
        '[]',
        '{"runtimeType":"other"}',
        '{"runtimeType":"mnemonic"}',
        '{"runtimeType":"mnemonic","mnemonicWords":"abandon"}',
        '{"runtimeType":"bytes","bytes":[1,2,3]}',
        '{"runtimeType":"mnemonic","mnemonicWords":["synthetic"]}',
      ]) {
        fake.seeds = {'seed_$fingerprint': value};
        final rescue = await open(fake);

        final inventory = inventoryOf(await rescue.reveal('1234'));

        expect(inventory.seeds, isEmpty, reason: value);
        expect(inventory.unreadableWallets, 1, reason: value);
        final _ = await rescue.close();
      }
    },
  );

  test(
    'a wallet that cannot be read is counted beside the readable one',
    () async {
      final fake = transport();
      final good = fingerprintOfWords(words);
      // Both entries belong to the prepared inventory; the second is stored
      // under words that derive another fingerprint.
      fake.seeds = {
        'seed_$good': mnemonicValue(words),
        'seed_00112233': mnemonicValue(words),
      };
      final rescue = await open(fake);

      final inventory = inventoryOf(await rescue.reveal('1234'));

      expect(inventory.seeds.single.fingerprint, good);
      expect(inventory.seeds.single.sealedWords, words);
      expect(inventory.unreadableWallets, 1);
      expect(inventory.mayMissWallets, isFalse);
    },
  );

  test(
    'a seed the native read could not open is counted as unreadable',
    () async {
      final fake = transport();
      final good = fingerprintOfWords(words);
      fake
        ..unreadableSeeds = ['seed_00112233']
        ..seeds = {'seed_$good': mnemonicValue(words)}
        ..preparation = LegacyPreparation(
          format: fake.preparation.format,
          pinRequired: fake.preparation.pinRequired,
          seedCount: 2,
          retryAfter: fake.preparation.retryAfter,
          preparation: fake.preparation.preparation,
        );
      final rescue = await open(fake);

      final inventory = inventoryOf(await rescue.reveal('1234'));

      expect(inventory.seeds.single.fingerprint, good);
      expect(inventory.unreadableWallets, 1);
    },
  );

  test(
    'a layout the native read could not open marks the inventory partial',
    () async {
      final fake = transport();
      final good = fingerprintOfWords(words);
      fake
        ..incomplete = true
        ..seeds = {'seed_$good': mnemonicValue(words)};
      final rescue = await open(fake);

      final inventory = inventoryOf(await rescue.reveal('1234'));

      expect(inventory.seeds, hasLength(1));
      expect(inventory.unreadableWallets, 0);
      expect(inventory.mayMissWallets, isTrue);
    },
  );

  group('the records of the oldest versions', () {
    final fingerprint = fingerprintOfWords(words);
    String seedRecord({List<Map<String, String>> passphrases = const []}) =>
        jsonEncode({
          'mnemonic': words.join(' '),
          'mnemonicFingerprint': fingerprint,
          'network': 'Mainnet',
          'passphrases': passphrases,
        });

    test('a bare fingerprint record is served', () async {
      final rescue = await open(
        transport(),
        seeds: {fingerprint: seedRecord()},
      );

      final seed = seedsOf(await rescue.reveal('1234')).single;

      expect(seed.hasPassphrase, isFalse);
      expect(seed.sealedWords, words);
    });

    test('its passphrases are a requirement flag, never a value', () async {
      final rescue = await open(
        transport(),
        seeds: {
          fingerprint: seedRecord(
            passphrases: [
              {'passphrase': 'correct horse', 'sourceFingerprint': 'aabbccdd'},
            ],
          ),
        },
      );

      expect(seedsOf(await rescue.reveal('1234')).single.hasPassphrase, isTrue);
    });

    test('a wallet record is served whatever fingerprint files it', () async {
      final rescue = await open(
        transport(),
        seeds: {
          'tn::aabbccdd_bip84': jsonEncode({
            'mnemonic': words.join(' '),
            'password': 'correct horse',
            'fingerprint': 'aabbccdd',
          }),
        },
      );

      final seed = seedsOf(await rescue.reveal('1234')).single;

      expect(seed.sealedWords, words);
      expect(seed.hasPassphrase, isTrue);
    });

    test('a wallet record without a phrase is not a missing wallet', () async {
      final rescue = await open(
        transport(),
        seeds: {
          fingerprint: seedRecord(),
          'aabbccdd_bip84': jsonEncode({'mnemonic': '', 'xpub': 'synthetic'}),
          'aabbccdd_other': 'not a wallet record',
        },
      );

      final seeds = seedsOf(await rescue.reveal('1234'));

      expect(seeds.single.sealedWords, words);
    });

    test('records holding no phrase at all are not a backup', () async {
      final rescue = await open(
        transport(),
        seeds: {
          'aabbccdd_bip84': jsonEncode({'mnemonic': ''}),
        },
      );

      expect(
        failureOf(await rescue.reveal('1234')),
        isA<LegacyStoreUnavailableFailure>(),
      );
    });

    test(
      'words that are not a mnemonic are a wallet that could not be read',
      () async {
        for (final name in [fingerprint, 'aabbccdd_bip84']) {
          final rescue = await open(
            transport(),
            seeds: {
              name: jsonEncode({'mnemonic': 'not a real phrase'}),
            },
          );

          final inventory = inventoryOf(await rescue.reveal('1234'));

          expect(inventory.seeds, isEmpty, reason: name);
          expect(inventory.unreadableWallets, 1, reason: name);
          final _ = await rescue.close();
        }
      },
    );

    test(
      'a damaged wallet record is never dropped from the inventory',
      () async {
        for (final value in ['{"mnemonic":"abandon aban', '[]', '"text"']) {
          final rescue = await open(
            transport(),
            seeds: {
              'seed_$fingerprint': mnemonicValue(words),
              'aabbccdd_bip84': value,
              'tn::11223344_bip84': value,
            },
          );

          final inventory = inventoryOf(await rescue.reveal('1234'));

          expect(inventory.seeds.single.fingerprint, fingerprint);
          expect(inventory.unreadableWallets, 2, reason: value);
          final _ = await rescue.close();
        }
      },
    );

    test(
      'the copy a later version filed under seed_ is the same card',
      () async {
        final rescue = await open(
          transport(),
          seeds: {
            fingerprint: seedRecord(),
            'seed_$fingerprint': mnemonicValue(words),
            '${fingerprint}_bip84': jsonEncode({'mnemonic': words.join(' ')}),
          },
        );

        final seeds = seedsOf(await rescue.reveal('1234'));

        expect(seeds.single.fingerprint, fingerprint);
      },
    );
  });

  test('a store that changed since prepare returns nothing', () async {
    final fake = transport();
    final good = fingerprintOfWords(words);
    // Prepared for two seeds, one survived: the inventory is not the one the
    // screen promised, so nothing is served, not even the one that reads.
    fake
      ..seeds = {'seed_$good': mnemonicValue(words)}
      ..preparation = LegacyPreparation(
        format: fake.preparation.format,
        pinRequired: fake.preparation.pinRequired,
        seedCount: 2,
        retryAfter: fake.preparation.retryAfter,
        preparation: fake.preparation.preparation,
      );
    final rescue = await open(fake);

    expect(
      failureOf(await rescue.reveal('1234')),
      isA<LegacyStoreUnavailableFailure>().having(
        (failure) => failure.problem,
        'problem',
        LegacyStoreProblem.changed,
      ),
    );
  });

  test('two names for one fingerprint are refused, not merged', () async {
    final fake = transport();
    final good = fingerprintOfWords(words);
    // The same fingerprint filed twice, in two cases the parser accepts.
    fake.seeds = {
      'seed_$good': mnemonicValue(words),
      'seed_${good.toUpperCase()}': mnemonicValue(words),
    };
    final rescue = await open(fake);

    expect(
      failureOf(await rescue.reveal('1234')),
      isA<LegacySeedUnreadableFailure>(),
    );
  });

  test('a name outside the whitelist is refused', () async {
    final fake = transport()..seeds = {'securityKey': '1234'};
    final rescue = await open(fake);

    expect(
      failureOf(await rescue.reveal('1234')),
      isA<LegacySeedUnreadableFailure>(),
    );
  });

  test('failures never carry the PIN', () async {
    final fake = transport()..revealStatus = LegacyRevealStatus.rejected;
    final rescue = await open(fake);

    final failure = failureOf(await rescue.reveal('4321'));

    expect(failure.logMessage, isNot(contains('4321')));
    expect(failure.toString(), isNot(contains('4321')));
  });

  test('a native denial is not authorized, not unreadable', () async {
    final fake = transport()..revealFailureCode = 'denied';
    final rescue = await open(fake);

    expect(
      failureOf(await rescue.reveal('1234')),
      isA<LegacyRescueNotAuthorizedFailure>(),
    );
    expect(fake.pins, ['1234']);
  });

  test('two openings stay bound to their own prepared store', () async {
    final firstFingerprint = fingerprintOfWords(words);
    final secondFingerprint = fingerprintOfWords(words, passphrase: 'other');
    final channel = _StoreSessionTransport(
      stamp: 'A',
      reply: LegacyRevealReply(
        status: LegacyRevealStatus.authorized,
        seeds: {'seed_$firstFingerprint': mnemonicValue(words)},
      ),
    );

    final first = await _openPrepared(channel);
    channel.replace(
      stamp: 'B',
      reply: LegacyRevealReply(
        status: LegacyRevealStatus.authorized,
        seeds: {
          'seed_$secondFingerprint': mnemonicValue(words, passphrase: 'other'),
        },
      ),
    );
    final second = await _openPrepared(channel);

    expect(
      failureOf(await first.reveal('')),
      isA<LegacyStoreUnavailableFailure>().having(
        (failure) => failure.problem,
        'problem',
        LegacyStoreProblem.changed,
      ),
    );

    expect((await first.close()).fold((_) => true, (_) => false), isTrue);
    expect(seedsOf(await second.reveal('')), hasLength(1));
    expect((await second.close()).fold((_) => true, (_) => false), isTrue);
  });

  test('two opens do not share a session', () async {
    final fake = transport()
      ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
    final first = await open(fake);
    final second = await open(fake);

    final firstSeeds = seedsOf(await first.reveal('1234'));
    final secondSeeds = seedsOf(await second.reveal('1234'));
    expect(secondSeeds.single.isCurrent, isTrue);

    expect((await first.close()).fold((_) => true, (_) => false), isTrue);

    // Closing one rescue revokes only the handles it produced.
    expect(firstSeeds.single.isCurrent, isFalse);
    expect(secondSeeds.single.isCurrent, isTrue);
    expect((await second.close()).fold((_) => true, (_) => false), isTrue);
  });

  test('a cancellation during the inspection never prepares', () async {
    final fake = transport();
    final gate = Completer<void>();
    fake.pendingInspection = gate;
    final cancellation = LegacyRescueCancellation();

    final opening = LegacyRescue.openWith(fake, cancellation: cancellation);
    await Future<void>.delayed(Duration.zero);
    expect(fake.calls, ['inspect']);

    // The screen is revoked while the native classification is suspended.
    final cancelling = cancellation.cancel();
    gate.complete();

    expect(failureOf(await opening), isA<LegacyRescueUnavailableFailure>());
    // Preparing adopts the historical budget of a screen nobody owns; a
    // cancelled open must not reach it.
    expect(fake.calls, ['inspect']);
    expect((await cancelling).fold((_) => true, (_) => false), isTrue);
    await open(fake);
  });

  test(
    'a cancellation that reaches a submitted preparation hands nothing back',
    () async {
      final fake = transport();
      final gate = Completer<void>();
      fake.pendingPreparation = gate;
      final cancellation = LegacyRescueCancellation();

      final opening = LegacyRescue.openWith(fake, cancellation: cancellation);
      await Future<void>.delayed(Duration.zero);
      expect(fake.calls, ['inspect', 'prepare']);

      // The caller is gone; the preparation holds no seed and no session, so
      // there is nothing to revoke while it is still suspended.
      expect(
        (await cancellation.cancel()).fold((_) => true, (_) => false),
        isTrue,
      );
      expect(fake.calls, ['inspect', 'prepare']);

      gate.complete();

      // The preparation that settles after the cancel is closed, never handed
      // to a screen that cannot end it.
      expect(failureOf(await opening), isA<LegacyRescueUnavailableFailure>());
      expect(fake.calls, ['inspect', 'prepare', 'lock']);

      // The engine is free again, and the fresh admission really prepares it.
      final rescue = await open(fake);
      expect(rescue.state.seedCount, 1);
      expect(fake.calls, ['inspect', 'prepare', 'lock', 'inspect', 'prepare']);
    },
  );

  test('a late cancel never revokes the admission that follows it', () async {
    final fake = transport();
    final gate = Completer<void>();
    fake.pendingPreparation = gate;
    final cancellation = LegacyRescueCancellation();

    final opening = LegacyRescue.openWith(fake, cancellation: cancellation);
    await Future<void>.delayed(Duration.zero);
    final cancelling = cancellation.cancel();
    gate.complete();
    expect(failureOf(await opening), isA<LegacyRescueUnavailableFailure>());
    expect((await cancelling).fold((_) => true, (_) => false), isTrue);

    // The next attempt owns its own session.
    final rescue = await open(
      fake,
      seeds: {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)},
    );
    seedsOf(await rescue.reveal('1234'));
    final before = fake.calls.length;

    // The ended token has nothing left to revoke: it must not lock the session
    // the new rescue holds.
    expect(
      (await cancellation.cancel()).fold((_) => true, (_) => false),
      isTrue,
    );
    expect(fake.calls.sublist(before), isEmpty);
    expect(rescue.state.seedCount, 1);
    expect((await rescue.close()).fold((_) => true, (_) => false), isTrue);
  });

  test('a cancel with no opening touches no engine', () async {
    final fake = transport();

    final unattached = LegacyRescueCancellation();
    expect((await unattached.cancel()).fold((_) => true, (_) => false), isTrue);
    expect(fake.calls, isEmpty);

    // A token cancelled before its open starts: the open never inspects.
    final early = LegacyRescueCancellation();
    final _ = await early.cancel();
    expect(
      failureOf(await openLegacyRescueForTest(fake, cancellation: early)),
      isA<LegacyRescueUnavailableFailure>(),
    );
    expect(fake.calls, isEmpty);
  });
}
