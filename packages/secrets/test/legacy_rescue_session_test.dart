import 'dart:async';
import 'dart:convert' show jsonEncode;
import 'dart:typed_data';

import 'package:bip32_keys/bip32_keys.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language, Mnemonic;
import 'package:convert/convert.dart' show hex;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';

/// Authorization and handles: one engine's grant, this rescue's token, and
/// nothing readable without both.
void main() {
  const words = [
    'abandon', 'abandon', 'abandon', 'abandon', 'abandon', 'abandon', //
    'abandon', 'abandon', 'abandon', 'abandon', 'abandon', 'about',
  ];
  const grant = 'grant-11111111111111111111111111111111';

  String fingerprintOfWords(List<String> words, {String passphrase = ''}) {
    final seed = Mnemonic.fromWords(
      words: words,
      language: Language.english,
      passphrase: passphrase,
    ).seed;
    return hex.encode(Bip32Keys.fromSeed(Uint8List.fromList(seed)).fingerprint);
  }

  String fingerprintOfBytes(List<int> bytes) =>
      hex.encode(Bip32Keys.fromSeed(Uint8List.fromList(bytes)).fingerprint);

  String mnemonicValue(List<String> words, {String? passphrase}) => jsonEncode({
    'runtimeType': 'mnemonic',
    'mnemonicWords': words,
    'passphrase': ?passphrase,
  });

  String bytesValue(List<int> bytes) =>
      jsonEncode({'runtimeType': 'bytes', 'bytes': bytes});

  FakeLegacyRescueTransport transport() => FakeLegacyRescueTransport()
    ..inspection = const LegacyInspection(
      format: LegacyStoreFormat.cbc,
      sourcePresent: true,
      priorStoreHint: true,
    )
    ..preparation = const LegacyPreparation(
      format: LegacyStoreFormat.cbc,
      pinRequired: true,
      seedCount: 2,
      retryAfter: Duration.zero,
    )
    ..authorization = const LegacyAuthorization(
      status: LegacyAuthorizationStatus.authorized,
      grant: grant,
      retryAfter: Duration.zero,
    );

  Future<LegacyRescue> open(
    FakeLegacyRescueTransport transport, {
    Map<String, String>? seeds,
  }) async {
    if (seeds != null) transport.seeds = seeds;
    final result = await openLegacyRescueForTest(transport);
    return switch (result) {
      Ok(:final value) => (value as LegacyRescueReady).rescue,
      Err(:final failure) => fail('unexpected failure ${failure.runtimeType}'),
    };
  }

  LegacyRescueFailure failureOf<T>(Result<T, LegacyRescueFailure> result) =>
      result.fold(
        (value) => fail('unexpected value ${value.runtimeType}'),
        (failure) => failure,
      );

  List<LegacySeedEntry> entriesOf(
    Result<List<LegacySeedEntry>, LegacyRescueFailure> result,
  ) => result.fold(
    (value) => value,
    (failure) => fail('unexpected failure ${failure.runtimeType}'),
  );

  /// The readable handles of a read, in the order the rescue returned them.
  List<LegacySeed> seedListOf(
    Result<List<LegacySeedEntry>, LegacyRescueFailure> result,
  ) => entriesOf(result).whereType<LegacySeed>().toList();

  test(
    'a correct PIN authorizes and the read hands out live handles',
    () async {
      final fake = transport();
      final rescue = await open(
        fake,
        seeds: {
          'seed_${fingerprintOfWords(words)}': mnemonicValue(words),
          'seed_${fingerprintOfBytes(List.generate(32, (i) => i))}': bytesValue(
            List.generate(32, (i) => i),
          ),
        },
      );

      final state = await rescue.authorize('1234');

      expect(
        state.fold(
          (value) => value.retryAfter,
          (failure) => fail('unexpected failure ${failure.runtimeType}'),
        ),
        Duration.zero,
      );
      expect(fake.pins, ['1234']);

      final seeds = seedListOf(await rescue.read());

      expect(fake.grants, [grant]);
      expect(seeds, hasLength(2));
      // Deterministic order, whatever the store's iteration order was.
      expect(
        seeds.map((s) => s.fingerprint).toList(),
        [...seeds.map((s) => s.fingerprint)]..sort(),
      );
      expect(seeds.map((s) => s.kind).toSet(), {
        LegacySeedKind.mnemonic,
        LegacySeedKind.bytes,
      });
      expect(seeds.every((s) => s.isCurrent), isTrue);
    },
  );

  test('a wrong PIN is rejected, counted, and authorizes nothing', () async {
    final fake = transport()
      ..authorization = const LegacyAuthorization(
        status: LegacyAuthorizationStatus.rejected,
        retryAfter: Duration.zero,
      );
    final rescue = await open(fake);

    final failure = failureOf(await rescue.authorize('9999'));

    expect(failure, isA<LegacyPinRejectedFailure>());
    expect(fake.pins, ['9999']);
    expect(
      failureOf(await rescue.read()),
      isA<LegacyRescueNotAuthorizedFailure>(),
    );
    expect(fake.grants, isEmpty);
  });

  test(
    'a locked budget refuses and reports the wait without comparing',
    () async {
      final fake = transport()
        ..authorization = const LegacyAuthorization(
          status: LegacyAuthorizationStatus.locked,
          retryAfter: Duration(seconds: 60),
        );
      final rescue = await open(fake);

      final failure = failureOf(await rescue.authorize('1234'));

      expect(
        failure,
        isA<LegacyPinLockedFailure>().having(
          (f) => f.retryAfter,
          'retryAfter',
          const Duration(seconds: 60),
        ),
      );
      expect(rescue.state.retryAfter, const Duration(seconds: 60));
      expect(
        failureOf(await rescue.read()),
        isA<LegacyRescueNotAuthorizedFailure>(),
      );
    },
  );

  test('a success resets the cooldown the state reported', () async {
    final fake = transport()
      ..preparation = const LegacyPreparation(
        format: LegacyStoreFormat.cbc,
        pinRequired: true,
        seedCount: 1,
        retryAfter: Duration(seconds: 30),
      );
    final rescue = await open(fake);
    expect(rescue.state.retryAfter, const Duration(seconds: 30));

    final state = await rescue.authorize('1234');

    expect(
      state.fold(
        (value) => value.retryAfter,
        (failure) => fail('unexpected failure ${failure.runtimeType}'),
      ),
      Duration.zero,
    );
    expect(rescue.state.retryAfter, Duration.zero);
  });

  test('an impossible guess is refused without spending an attempt', () async {
    final fake = transport();
    final rescue = await open(fake);

    expect(
      failureOf(await rescue.authorize('')),
      isA<LegacyPinRejectedFailure>(),
    );
    expect(
      failureOf(await rescue.authorize('x' * 129)),
      isA<LegacyPinRejectedFailure>(),
    );
    expect(fake.pins, isEmpty);
  });

  test('a store without a PIN authorizes without a comparison', () async {
    final fake = transport()
      ..preparation = const LegacyPreparation(
        format: LegacyStoreFormat.cbc,
        pinRequired: false,
        seedCount: 1,
        retryAfter: Duration.zero,
      );
    final rescue = await open(fake);

    final state = await rescue.authorize('');

    expect(
      state.fold(
        (value) => value.pinRequired,
        (failure) => fail('unexpected failure ${failure.runtimeType}'),
      ),
      isFalse,
    );
    // The native side decided that, not a local shortcut.
    expect(fake.calls, contains('authorize'));
  });

  test('the throttle failing closed is its own retryable failure', () async {
    final fake = transport()
      ..authorizeFailure = const LegacyRescueException('throttle');
    final rescue = await open(fake);

    expect(
      failureOf(await rescue.authorize('1234')),
      isA<LegacyRescueThrottleUnavailableFailure>(),
    );
  });

  test('close revokes the grant and the handles it handed out', () async {
    final fake = transport();
    final rescue = await open(
      fake,
      seeds: {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)},
    );
    final _ = await rescue.authorize('1234');
    final seeds = seedListOf(await rescue.read());
    expect(seeds.single.isCurrent, isTrue);

    expect((await rescue.close()).fold((_) => true, (_) => false), isTrue);

    expect(seeds.single.isCurrent, isFalse);
    expect(
      failureOf(await rescue.read()),
      isA<LegacyRescueNotAuthorizedFailure>(),
    );
    expect(fake.calls.where((call) => call == 'lock'), hasLength(1));

    // Idempotent: a second close does not call the engine again.
    expect((await rescue.close()).fold((_) => true, (_) => false), isTrue);
    expect(fake.calls.where((call) => call == 'lock'), hasLength(1));
    // Nothing reaches the native side after a close.
    expect(
      failureOf(await rescue.authorize('1234')),
      isA<LegacyRescueNotAuthorizedFailure>(),
    );
    expect(fake.pins, ['1234']);
  });

  test(
    'a close the engine refused is retried, never reported as done',
    () async {
      final fake = transport();
      final rescue = await open(
        fake,
        seeds: {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)},
      );
      final _ = await rescue.authorize('1234');
      final seeds = seedListOf(await rescue.read());

      fake.lockFailure = const LegacyRescueException('unavailable');
      expect(
        failureOf(await rescue.close()),
        isA<LegacyRescueUnavailableFailure>(),
      );

      // The local revocation did not wait for the engine: no handle is current
      // and nothing new can be authorized, even though the grant still exists.
      expect(seeds.single.isCurrent, isFalse);
      expect(
        failureOf(await rescue.read()),
        isA<LegacyRescueNotAuthorizedFailure>(),
      );
      expect(fake.calls.where((call) => call == 'lock'), hasLength(1));

      // The retry reaches the engine again and only then is the close done.
      fake.lockFailure = null;
      expect((await rescue.close()).fold((_) => true, (_) => false), isTrue);
      expect(fake.calls.where((call) => call == 'lock'), hasLength(2));
      expect((await rescue.close()).fold((_) => true, (_) => false), isTrue);
      expect(fake.calls.where((call) => call == 'lock'), hasLength(2));
    },
  );

  test('a superseded authorization cannot become the live one', () async {
    final fake = transport();
    final rescue = await open(fake);
    final gate = Completer<void>();
    fake.pendingAuthorization = gate;

    final pending = rescue.authorize('1234');
    // The flow is closed while the native comparison is still running.
    final _ = await rescue.close();
    gate.complete();
    final result = await pending;

    expect(failureOf(result), isA<LegacyRescueNotAuthorizedFailure>());
    // The stale grant is dropped, not stored: closing already revoked the
    // engine's grant, and a late comparison must not revoke a newer session.
    expect(fake.calls.where((call) => call == 'lock'), hasLength(1));
    expect(
      failureOf(await rescue.read()),
      isA<LegacyRescueNotAuthorizedFailure>(),
    );
  });

  test('a read that lands after a close is refused', () async {
    final fake = transport();
    final rescue = await open(
      fake,
      seeds: {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)},
    );
    final _ = await rescue.authorize('1234');
    final gate = Completer<void>();
    fake.pendingRead = gate;

    final pending = rescue.read();
    final _ = await rescue.close();
    gate.complete();

    expect(failureOf(await pending), isA<LegacyRescueNotAuthorizedFailure>());
  });

  test('one unreadable seed never hides the readable ones', () async {
    final fake = transport();
    final good = fingerprintOfWords(words);
    // The words derive another fingerprint, so the second entry cannot be
    // served as `seed_00112233`.
    final rescue = await open(
      fake,
      seeds: {
        'seed_$good': mnemonicValue(words),
        'seed_00112233': mnemonicValue(words),
      },
    );
    final _ = await rescue.authorize('1234');

    final entries = entriesOf(await rescue.read());

    expect(entries, hasLength(2));
    expect(entries.map((entry) => entry.fingerprint).toList(), [
      '00112233',
      good,
    ]);
    final readable = entries.whereType<LegacySeed>().single;
    expect(readable.fingerprint, good);
    expect(readable.isCurrent, isTrue);
    expect(
      entries.whereType<UnreadableLegacySeed>().single.fingerprint,
      '00112233',
    );
  });

  test('a seed the native read could not open is a typed entry', () async {
    final fake = transport();
    final good = fingerprintOfWords(words);
    // The native side authenticated one value and could not open the other:
    // the damaged fingerprint is reported, the sibling is still served, and
    // both belong to the prepared inventory.
    fake
      ..unreadableSeeds = ['seed_00112233']
      ..seeds = {'seed_$good': mnemonicValue(words)}
      ..preparation = LegacyPreparation(
        format: fake.preparation.format,
        pinRequired: fake.preparation.pinRequired,
        seedCount: 2,
        retryAfter: fake.preparation.retryAfter,
      );
    final rescue = await open(fake);
    final _ = await rescue.authorize('1234');

    final entries = entriesOf(await rescue.read());

    expect(entries, hasLength(2));
    expect(entries.whereType<LegacySeed>().single.fingerprint, good);
    expect(
      entries.whereType<UnreadableLegacySeed>().single.fingerprint,
      '00112233',
    );
  });

  test('a store that changed since prepare returns no partial list', () async {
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
      );
    final rescue = await open(fake);
    final _ = await rescue.authorize('1234');

    expect(
      failureOf(await rescue.read()),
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
    final _ = await rescue.authorize('1234');

    expect(failureOf(await rescue.read()), isA<LegacySeedUnreadableFailure>());
  });

  test('an unreadable value is an unreadable entry, never a leak', () async {
    final fake = transport();
    final fingerprint = fingerprintOfWords(words);
    fake.seeds = {'seed_$fingerprint': 'not json'};
    final rescue = await open(fake);
    final _ = await rescue.authorize('1234');

    for (final value in [
      'not json',
      '[]',
      '{"runtimeType":"other"}',
      '{"runtimeType":"mnemonic"}',
      '{"runtimeType":"mnemonic","mnemonicWords":"abandon"}',
      '{"runtimeType":"bytes","bytes":[1,"2"]}',
      '{"runtimeType":"bytes","bytes":[256]}',
    ]) {
      fake.seeds = {'seed_$fingerprint': value};
      final entries = entriesOf(await rescue.read());
      final entry = entries.single;
      expect(entry, isA<UnreadableLegacySeed>(), reason: value);
      expect(entry.fingerprint, fingerprint, reason: value);
      // The stored value is gone, not merely unrendered: the only thing the
      // capability keeps is the identity of the wallet that needs another path.
      expect(entry.toString(), isNot(contains(value)), reason: value);
    }

    // A name outside the whitelist is refused even if the native side sent it:
    // that is a channel that is not this build's, not a bad wallet.
    fake.seeds = {'securityKey': '1234'};
    expect(failureOf(await rescue.read()), isA<LegacySeedUnreadableFailure>());
  });

  test('a passphrase is kept and a missing one stays missing', () async {
    final fake = transport();
    final rescue = await open(fake);
    final withPassphrase = fingerprintOfWords(
      words,
      passphrase: 'correct horse',
    );
    final without = fingerprintOfWords(words);
    fake.seeds = {
      'seed_$withPassphrase': mnemonicValue(words, passphrase: 'correct horse'),
      'seed_$without': mnemonicValue(words),
    };
    final _ = await rescue.authorize('1234');

    final seeds = seedListOf(await rescue.read());

    expect(seeds, hasLength(2));
    // Both stored values are readable handles, and the handles keep the
    // distinct values apart by fingerprint, so both are representable and
    // neither is silently deduplicated.
    final handles = seeds.whereType<LegacySeed>().toList();
    expect(handles, hasLength(2));
    expect(handles.map((s) => s.kind), everyElement(LegacySeedKind.mnemonic));
    expect(handles.map((s) => s.fingerprint).toSet(), {
      withPassphrase,
      without,
    });
  });

  test('failures never carry the PIN or the grant', () async {
    final fake = transport()
      ..authorization = const LegacyAuthorization(
        status: LegacyAuthorizationStatus.rejected,
        retryAfter: Duration.zero,
      );
    final rescue = await open(fake);

    final failure = failureOf(await rescue.authorize('4321'));

    expect(failure.logMessage, isNot(contains('4321')));
    expect(failure.logMessage, isNot(contains(grant)));
    expect(failure.toString(), isNot(contains('4321')));
  });

  test(
    'native grant denials on read are not authorized, not unreadable',
    () async {
      final fake = transport();
      final rescue = await open(fake);
      final _ = await rescue.authorize('1234');
      fake.readFailure = const LegacyRescueException('denied');

      expect(
        failureOf(await rescue.read()),
        isA<LegacyRescueNotAuthorizedFailure>(),
      );
    },
  );

  test(
    'an authorization a lock invalidated is not authorized, not a throttle',
    () async {
      final fake = transport()
        ..seeds = {'seed_${fingerprintOfWords(words)}': ''};
      final rescue = await open(fake);
      // The native side denies a request whose grant generation a lock moved.
      fake.authorizeFailure = const LegacyRescueException('denied');

      expect(
        failureOf(await rescue.authorize('1234')),
        isA<LegacyRescueNotAuthorizedFailure>(),
      );
      expect(fake.pins, ['1234']);
    },
  );

  group('one session owner per engine', () {
    test('a second open is refused and the first session stays live', () async {
      final fake = transport();
      final rescue = await open(
        fake,
        seeds: {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)},
      );
      final _ = await rescue.authorize('1234');
      final seeds = seedListOf(await rescue.read());

      final second = await openLegacyRescueForTest(fake);

      expect(failureOf(second), isA<LegacyRescueInUseFailure>());
      // The refused open touched nothing native: no second inspection, and no
      // preparation that would replace the grant the first session holds.
      expect(fake.calls, ['inspect', 'prepare', 'authorize', 'readSeeds']);
      expect(fake.calls.where((call) => call == 'prepare'), hasLength(1));
      expect(seeds.single.isCurrent, isTrue);
    });

    test('a second open is refused even before the first authorizes', () async {
      final fake = transport();
      final _ = await open(fake);

      expect(
        failureOf(await openLegacyRescueForTest(fake)),
        isA<LegacyRescueInUseFailure>(),
      );
      expect(fake.calls.where((call) => call == 'prepare'), hasLength(1));
    });

    test('a confirmed close frees the engine for the next owner', () async {
      final fake = transport();
      final first = await open(
        fake,
        seeds: {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)},
      );
      expect((await first.close()).fold((_) => true, (_) => false), isTrue);

      final second = await open(fake);
      expect(fake.calls.where((call) => call == 'prepare'), hasLength(2));
      final _ = await second.authorize('1234');
      final seeds = seedListOf(await second.read());

      // A close already confirmed cannot revoke the owner that came after it:
      // it never reaches the engine again, and the second grant stays live.
      expect((await first.close()).fold((_) => true, (_) => false), isTrue);
      expect(fake.calls.where((call) => call == 'lock'), hasLength(1));
      expect(second.state.seedCount, 1);
      expect(seeds.single.isCurrent, isTrue);
      expect(seedListOf(await second.read()), hasLength(1));

      expect((await second.close()).fold((_) => true, (_) => false), isTrue);
    });

    test('an unconfirmed close keeps the engine owned', () async {
      final fake = transport();
      final first = await open(fake);

      fake.lockFailure = const LegacyRescueException('unavailable');
      expect(
        failureOf(await first.close()),
        isA<LegacyRescueUnavailableFailure>(),
      );
      // The engine may still hold the grant, so it is not handed to a second
      // owner; only the retried, confirmed close releases it.
      expect(
        failureOf(await openLegacyRescueForTest(fake)),
        isA<LegacyRescueInUseFailure>(),
      );

      fake.lockFailure = null;
      expect((await first.close()).fold((_) => true, (_) => false), isTrue);
      await open(fake);
    });

    test('a failed open releases the engine', () async {
      final fake = transport()
        ..prepareFailure = const LegacyRescueException('inconsistent');
      expect(
        failureOf(await openLegacyRescueForTest(fake)),
        isA<LegacyStoreUnavailableFailure>(),
      );

      fake.prepareFailure = null;
      await open(fake);
    });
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
    // Preparation initializes the PIN state of a session nobody owns; a
    // cancelled open must not reach it.
    expect(fake.calls, ['inspect']);
    // The opening released the engine as it settled: the next open may have it.
    expect((await cancelling).fold((_) => true, (_) => false), isTrue);
    await open(fake);
  });

  group('a cancellation that reaches a submitted preparation', () {
    test('locks that engine before the preparation answers', () async {
      final fake = transport();
      final gate = Completer<void>();
      fake.pendingPreparation = gate;
      final cancellation = LegacyRescueCancellation();

      final opening = LegacyRescue.openWith(fake, cancellation: cancellation);
      await Future<void>.delayed(Duration.zero);
      expect(fake.calls, ['inspect', 'prepare']);

      final cancelling = cancellation.cancel();
      await Future<void>.delayed(Duration.zero);
      // The ticket this preparation took is revoked on the same engine, while
      // the read is still suspended.
      expect(fake.calls, ['inspect', 'prepare', 'lock']);

      // The engine stays owned: a second open cannot prepare over a
      // preparation whose ticket the cancelled opening still owns.
      expect(
        failureOf(await openLegacyRescueForTest(fake)),
        isA<LegacyRescueInUseFailure>(),
      );

      gate.complete();

      // A success that settles after the lock is never adopted.
      expect(failureOf(await opening), isA<LegacyRescueUnavailableFailure>());
      expect((await cancelling).fold((_) => true, (_) => false), isTrue);

      // The engine is free again, and the fresh admission really prepares it.
      final rescue = await open(fake);
      expect(rescue.state.seedCount, 2);
      expect(fake.calls, ['inspect', 'prepare', 'lock', 'inspect', 'prepare']);
    });

    test(
      'a refused lock keeps the engine owned until it is confirmed',
      () async {
        final fake = transport()
          ..lockFailure = const LegacyRescueException('unavailable')
          ..pendingPreparation = Completer<void>();
        final cancellation = LegacyRescueCancellation();

        final opening = LegacyRescue.openWith(fake, cancellation: cancellation);
        await Future<void>.delayed(Duration.zero);
        expect(fake.calls, ['inspect', 'prepare']);

        expect(
          failureOf(await cancellation.cancel()),
          isA<LegacyRescueUnavailableFailure>(),
        );
        expect(fake.calls.where((call) => call == 'lock'), hasLength(1));

        // The ticket is not confirmed gone, so no second owner enters.
        expect(
          failureOf(await openLegacyRescueForTest(fake)),
          isA<LegacyRescueInUseFailure>(),
        );

        fake.pendingPreparation?.complete();
        await Future<void>.delayed(Duration.zero);

        fake.lockFailure = null;
        expect(
          (await cancellation.cancel()).fold((_) => true, (_) => false),
          isTrue,
        );
        expect(fake.calls.where((call) => call == 'lock'), hasLength(2));
        expect(failureOf(await opening), isA<LegacyRescueUnavailableFailure>());

        await open(fake);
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

      // The next attempt owns the engine and its grant.
      final rescue = await open(fake);
      final _ = await rescue.authorize('1234');
      final before = fake.calls.length;

      // The ended token has nothing left to revoke: it must not lock the grant
      // the new rescue holds.
      expect(
        (await cancellation.cancel()).fold((_) => true, (_) => false),
        isTrue,
      );
      expect(fake.calls.sublist(before), isEmpty);
      expect(rescue.state.seedCount, 2);
    });

    test('a cancel with no opening locks nothing', () async {
      final fake = transport();

      final cancellation = LegacyRescueCancellation();
      expect(
        (await cancellation.cancel()).fold((_) => true, (_) => false),
        isTrue,
      );
      expect(fake.calls, isEmpty);

      // A token handed to an open the engine refused owns nothing either.
      final blocked = LegacyRescueCancellation();
      final first = await open(fake);
      expect(
        failureOf(await openLegacyRescueForTest(fake, cancellation: blocked)),
        isA<LegacyRescueInUseFailure>(),
      );
      final before = fake.calls.length;
      expect((await blocked.cancel()).fold((_) => true, (_) => false), isTrue);
      expect(fake.calls.sublist(before), isEmpty);
      expect((await first.close()).fold((_) => true, (_) => false), isTrue);
    });
  });
}
