import 'dart:async';
import 'dart:convert' show jsonEncode;
import 'dart:typed_data';

import 'package:bip32_keys/bip32_keys.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language, Mnemonic;
import 'package:convert/convert.dart' show hex;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' as secrets;
import 'package:secrets/testing.dart';
import 'package:startup/testing.dart';

/// The real adapter over the package's scripted native transport.
///
/// These tests exercise the concrete [LegacyRescueAdapter] and the real
/// [secrets.LegacyRescue] lifecycle: they are the composition's proof that the
/// ports are backed by the native capability and not only by fakes.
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

  String fingerprintOfBytes(List<int> bytes) =>
      hex.encode(Bip32Keys.fromSeed(Uint8List.fromList(bytes)).fingerprint);

  String mnemonicValue(List<String> words, {String? passphrase}) => jsonEncode({
    'runtimeType': 'mnemonic',
    'mnemonicWords': words,
    'passphrase': ?passphrase,
  });

  String bytesValue(List<int> bytes) =>
      jsonEncode({'runtimeType': 'bytes', 'bytes': bytes});

  /// Two readable seeds plus one malformed entry with its own valid filename.
  Map<String, String> mixedSeeds() {
    final bytes = List<int>.generate(32, (index) => index);
    return {
      'seed_${fingerprintOfWords(words)}': mnemonicValue(words),
      'seed_${fingerprintOfBytes(bytes)}': bytesValue(bytes),
      'seed_${fingerprintOfBytes(List<int>.generate(32, (index) => 255 - index))}':
          'not a legacy seed record',
    };
  }

  LegacyRescueAdapter adapterFor(
    LegacyRescueTransport transport, {
    void Function(secrets.LegacyRescue rescue)? onOpen,
  }) => LegacyRescueAdapter(
    open: ({secrets.LegacyRescueCancellation? cancellation}) async {
      final result = await openLegacyRescueForTest(
        transport,
        cancellation: cancellation,
      );
      if (result case Ok(value: secrets.LegacyRescueReady(:final rescue))) {
        onOpen?.call(rescue);
      }
      return result;
    },
  );

  LegacyRescueAdapter failingOpener(secrets.LegacyRescueFailure failure) =>
      LegacyRescueAdapter(
        open: ({secrets.LegacyRescueCancellation? cancellation}) async =>
            Err(failure),
      );

  Future<LegacyRescueReady> admitted(LegacyRescueAdapter adapter) async =>
      _ready(_value<LegacyRescueAdmission>(await adapter.inspect()));

  Future<LegacyRescueReady> authorized(
    LegacyRescueAdapter adapter, {
    String pin = '1234',
  }) async {
    _value<LegacyRescueAdmission>(await adapter.inspect());
    _value<void>(await adapter.authorize(pin));
    return admitted(adapter);
  }

  group('admission', () {
    test(
      'a prepared legacy store is admitted once through the native capability',
      () async {
        final transport = FakeLegacyRescueTransport()
          ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
        final adapter = adapterFor(transport);

        final ready = await admitted(adapter);

        expect(ready.pinRequired, isTrue);
        expect(ready.wallets, hasLength(1));
        expect(ready.wallets.single.isReadable, isTrue);
        expect(ready.pinLockout, Duration.zero);
        expect(transport.calls, ['inspect', 'prepare']);
      },
    );

    test(
      'the prepared cooldown is reported as the native budget says',
      () async {
        final transport = FakeLegacyRescueTransport()
          ..preparation = const LegacyPreparation(
            format: LegacyStoreFormat.cbc,
            pinRequired: true,
            seedCount: 1,
            retryAfter: Duration(seconds: 30),
          )
          ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};

        final ready = await admitted(adapterFor(transport));

        expect(ready.pinLockout, const Duration(seconds: 30));
      },
    );

    test(
      'a prepared store with no seed fails closed before opening a session',
      () async {
        final transport = FakeLegacyRescueTransport()..seeds = {};
        final adapter = adapterFor(transport);

        final failure = _failure(await adapter.inspect());

        expect(failure, isA<LegacyRescueStoreAmbiguousFailure>());
        // The repository rejects the zero-seed preparation before creating a
        // rescue session or native grant, so there is nothing left to release.
        expect(transport.calls, ['inspect', 'prepare']);
      },
    );

    test(
      'a fresh install and a modern store are nominal, not failures',
      () async {
        final fresh = FakeLegacyRescueTransport()
          ..inspection = const LegacyInspection(
            format: LegacyStoreFormat.empty,
            sourcePresent: false,
            priorStoreHint: false,
          );
        final modern = FakeLegacyRescueTransport()
          ..inspection = const LegacyInspection(
            format: LegacyStoreFormat.gcm,
            sourcePresent: true,
            priorStoreHint: true,
          );

        final freshAdmission = _value(await adapterFor(fresh).inspect());
        final modernAdmission = _value(await adapterFor(modern).inspect());

        expect(
          (freshAdmission as LegacyRescueNotApplicable).reason,
          LegacyRescueNotApplicableReason.freshInstall,
        );
        expect(
          (modernAdmission as LegacyRescueNotApplicable).reason,
          LegacyRescueNotApplicableReason.modernStore,
        );
      },
    );

    test('surviving data without a store is blocked, never a rescue', () async {
      final missing = FakeLegacyRescueTransport()
        ..inspection = const LegacyInspection(
          format: LegacyStoreFormat.empty,
          sourcePresent: false,
          priorStoreHint: true,
        );
      final ambiguous = FakeLegacyRescueTransport()
        ..inspection = const LegacyInspection(
          format: LegacyStoreFormat.mixed,
          sourcePresent: true,
          priorStoreHint: true,
        );

      final missingAdmission = _value(await adapterFor(missing).inspect());
      final ambiguousAdmission = _value(await adapterFor(ambiguous).inspect());

      expect(
        (missingAdmission as LegacyRescueBlocked).cause,
        LegacyRescueBlockedCause.storeMissing,
      );
      expect(
        (ambiguousAdmission as LegacyRescueBlocked).cause,
        LegacyRescueBlockedCause.storeAmbiguous,
      );
    });

    test('store failures split into unreadable and ambiguous', () async {
      for (final problem in [
        secrets.LegacyStoreProblem.locked,
        secrets.LegacyStoreProblem.unreadable,
      ]) {
        final failure = _failure(
          await failingOpener(secrets.LegacyStoreUnavailableFailure(problem))
              .inspect(),
        );
        expect(
          failure,
          isA<LegacyRescueStoreUnreadableFailure>(),
          reason: '$problem',
        );
      }
      for (final problem in [
        secrets.LegacyStoreProblem.changed,
        secrets.LegacyStoreProblem.inconsistent,
        secrets.LegacyStoreProblem.unsupported,
      ]) {
        final failure = _failure(
          await failingOpener(secrets.LegacyStoreUnavailableFailure(problem))
              .inspect(),
        );
        expect(
          failure,
          isA<LegacyRescueStoreAmbiguousFailure>(),
          reason: '$problem',
        );
      }
      for (final failure in <secrets.LegacyRescueFailure>[
        const secrets.LegacyRescueUnavailableFailure(),
        const secrets.LegacySeedUnreadableFailure(),
      ]) {
        expect(
          _failure(await failingOpener(failure).inspect()),
          isA<LegacyRescueStoreUnreadableFailure>(),
        );
      }
    });

    test(
      'an opener that throws becomes the bounded unreadable state',
      () async {
        // The opener crosses the native boundary; whether it throws before or
        // after its first suspension, nothing may escape the adapter.
        final openers = <LegacyRescueOpener>[
          ({cancellation}) async => throw Exception('plugin went away'),
          ({cancellation}) => throw Exception('plugin went away'),
        ];
        for (final opener in openers) {
          final adapter = LegacyRescueAdapter(open: opener);
          expect(
            _failure(await adapter.inspect()),
            isA<LegacyRescueStoreUnreadableFailure>(),
          );
        }
      },
    );
  });

  group('authorization', () {
    test('a wrong PIN is rejected without an invented attempt count', () async {
      final transport = FakeLegacyRescueTransport()
        ..authorization = const LegacyAuthorization(
          status: LegacyAuthorizationStatus.rejected,
          retryAfter: Duration.zero,
        )
        ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
      final adapter = adapterFor(transport);
      await admitted(adapter);

      final failure = _failure(await adapter.authorize('9999'));

      expect(failure, isA<LegacyRescuePinRejectedFailure>());
      expect(transport.pins, ['9999']);
    });

    test(
      'a PIN submitted to an already-authorized rescue is compared',
      () async {
        final transport = FakeLegacyRescueTransport()
          ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
        final adapter = adapterFor(transport);
        await authorized(adapter);
        expect(transport.pins, ['1234']);

        // The session stayed authorized after the first success. A later guess
        // is compared natively, never answered from the adapter's own belief
        // that it is already open.
        transport.authorization = const LegacyAuthorization(
          status: LegacyAuthorizationStatus.rejected,
          retryAfter: Duration.zero,
        );
        final failure = _failure(await adapter.authorize('9999'));

        expect(failure, isA<LegacyRescuePinRejectedFailure>());
        expect(transport.pins, ['1234', '9999']);
      },
    );

    test('a locked budget reports the native cooldown in seconds', () async {
      final transport = FakeLegacyRescueTransport()
        ..authorization = const LegacyAuthorization(
          status: LegacyAuthorizationStatus.locked,
          retryAfter: Duration(seconds: 60),
        )
        ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
      final adapter = adapterFor(transport);
      await admitted(adapter);

      final failure = _failure(await adapter.authorize('1234'));

      expect(
        failure,
        isA<LegacyRescuePinLockedFailure>().having(
          (value) => value.remainingSeconds,
          'remainingSeconds',
          60,
        ),
      );
    });

    test('authorizing before admission is refused locally', () async {
      final transport = FakeLegacyRescueTransport();
      final adapter = adapterFor(transport);

      expect(
        _failure(await adapter.authorize('1234')),
        isA<LegacyRescuePinUnavailableFailure>(),
      );
      expect(transport.calls, isEmpty);
    });

    test('the entered PIN stays out of the rescue and its failures', () async {
      final transport = FakeLegacyRescueTransport()
        ..authorization = const LegacyAuthorization(
          status: LegacyAuthorizationStatus.rejected,
          retryAfter: Duration.zero,
        )
        ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
      final adapter = adapterFor(transport);
      await admitted(adapter);

      final failure = _failure(await adapter.authorize('4242'));

      expect(transport.pins, ['4242']);
      expect(failure.logMessage, isNot(contains('4242')));
      expect(failure.toString(), isNot(contains('4242')));
    });

    test(
      'a PIN-protected store is never guessed open after a revoke',
      () async {
        final transport = FakeLegacyRescueTransport()
          ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
        final adapter = adapterFor(transport);
        final ready = await admitted(adapter);
        _value(await adapter.revoke());

        expect(
          _failure(await adapter.readSecret(ready.wallets.first.ref)),
          isA<LegacyRescuePinUnavailableFailure>(),
        );
        expect(transport.pins, isEmpty);

        // The user can still reopen it with the PIN: a fresh rescue is admitted
        // and compared against the expected inventory before it is authorized.
        _value(await adapter.authorize('1234'));
        expect(transport.pins, ['1234']);
        final reopened = await admitted(adapter);
        expect(
          _value(await adapter.readSecret(reopened.wallets.first.ref))
              .isCurrent,
          isTrue,
        );
      },
    );
  });

  group('reading', () {
    test(
      'one unreadable wallet keeps its position beside readable ones',
      () async {
        final transport = FakeLegacyRescueTransport()..seeds = mixedSeeds();
        final adapter = adapterFor(transport);
        await authorized(adapter);

        final ready = await admitted(adapter);

        expect(ready.wallets, hasLength(3));
        expect(
          ready.wallets.where((wallet) => !wallet.isReadable),
          hasLength(1),
        );
        for (final wallet in ready.wallets) {
          final result = await adapter.readSecret(wallet.ref);
          if (wallet.isReadable) {
            final secret = _value(result);
            expect(secret.isCurrent, isTrue);
          } else {
            expect(
              _failure(result),
              isA<LegacyRescueSecretUnreadableFailure>(),
            );
          }
        }
      },
    );

    test(
      'the adapter exposes a safe recovery kind, never seed material',
      () async {
        final transport = FakeLegacyRescueTransport()..seeds = mixedSeeds();
        final adapter = adapterFor(transport);
        await authorized(adapter);

        final ready = await admitted(adapter);

        expect(
          ready.wallets
              .map((wallet) => wallet.recovery)
              .whereType<LegacyRescueRecoveryKind>()
              .toSet(),
          {
            LegacyRescueRecoveryKind.mnemonic,
            LegacyRescueRecoveryKind.bytesOnly,
          },
        );

        final handleKinds = <LegacyRescueRecoveryKind>{};
        for (final wallet in ready.wallets) {
          final result = await adapter.readSecret(wallet.ref);
          if (result case Ok(:final value)) handleKinds.add(value.recovery);
        }
        expect(handleKinds, {
          LegacyRescueRecoveryKind.mnemonic,
          LegacyRescueRecoveryKind.bytesOnly,
        });
      },
    );

    test(
      'a post-authorization inspection reads instead of reopening',
      () async {
        final transport = FakeLegacyRescueTransport()
          ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
        final adapter = adapterFor(transport);
        await authorized(adapter);

        await admitted(adapter);

        expect(
          transport.calls.where((call) => call == 'inspect'),
          hasLength(1),
        );
        expect(
          transport.calls.where((call) => call == 'prepare'),
          hasLength(1),
        );
        expect(transport.calls, contains('readSeeds'));
        expect(
          transport.calls.where((call) => call == 'lock'),
          isEmpty,
          reason:
              'an authorized session is read as is, never closed and reopened',
        );
      },
    );

    test('a store holding a different count fails globally', () async {
      final transport = FakeLegacyRescueTransport()
        ..seeds = {
          'seed_${fingerprintOfWords(words)}': mnemonicValue(words),
          'seed_${fingerprintOfBytes(List<int>.generate(32, (i) => i))}':
              bytesValue(List<int>.generate(32, (i) => i)),
        };
      final adapter = adapterFor(transport);
      final ready = await authorized(adapter);

      // The store now holds one seed while the prepared inventory said two.
      transport.seeds = {
        'seed_${fingerprintOfWords(words)}': mnemonicValue(words),
      };
      transport.preparation = const LegacyPreparation(
        format: LegacyStoreFormat.cbc,
        pinRequired: true,
        seedCount: 2,
        retryAfter: Duration.zero,
      );

      expect(
        _failure(await adapter.readSecret(ready.wallets.first.ref)),
        isA<LegacyRescueStoreAmbiguousFailure>(),
      );
    });

    test('a same-count replacement of the seeds fails globally', () async {
      final transport = FakeLegacyRescueTransport()
        ..seeds = {
          'seed_${fingerprintOfWords(words)}': mnemonicValue(words),
          'seed_${fingerprintOfBytes(List<int>.generate(32, (i) => i))}':
              bytesValue(List<int>.generate(32, (i) => i)),
        };
      final adapter = adapterFor(transport);
      final ready = await authorized(adapter);
      _value(await adapter.readSecret(ready.wallets.first.ref));

      // Same count, different identities: the prepared inventory changed under
      // the session, so nothing may be served as if it were the same store.
      transport.seeds = {
        'seed_${fingerprintOfBytes(List<int>.generate(32, (i) => 255 - i))}':
            bytesValue(List<int>.generate(32, (i) => 255 - i)),
        'seed_${fingerprintOfBytes(List<int>.generate(32, (i) => i + 1))}':
            bytesValue(List<int>.generate(32, (i) => i + 1)),
      };

      expect(
        _failure(await adapter.readSecret(ready.wallets.first.ref)),
        isA<LegacyRescueStoreAmbiguousFailure>(),
      );
    });

    test('a grant revoked outside the adapter fails closed', () async {
      late secrets.LegacyRescue rescue;
      final transport = FakeLegacyRescueTransport()
        ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
      final adapter = adapterFor(
        transport,
        onOpen: (opened) => rescue = opened,
      );
      final ready = await authorized(adapter);

      // Another owner of the same engine revoked the native grant.
      _secretOk(await rescue.close());

      expect(
        _failure(await adapter.readSecret(ready.wallets.first.ref)),
        isA<LegacyRescueStoreAmbiguousFailure>(),
      );
    });

    test('revoking invalidates a handed-out handle immediately', () async {
      final transport = FakeLegacyRescueTransport()
        ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
      final adapter = adapterFor(transport);
      final ready = await authorized(adapter);
      final secret = _value(await adapter.readSecret(ready.wallets.first.ref));
      expect(secret.isCurrent, isTrue);

      _value(await adapter.revoke());

      expect(secret.isCurrent, isFalse);
      expect(
        _failure(await adapter.readSecret(ready.wallets.first.ref)),
        isA<LegacyRescuePinUnavailableFailure>(),
      );
    });

    test('a stale read neither caches nor authorizes', () async {
      final transport = FakeLegacyRescueTransport()
        ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
      final adapter = adapterFor(transport);
      final ready = await authorized(adapter);

      final pending = Completer<void>();
      transport.pendingRead = pending;
      final reading = adapter.readSecret(ready.wallets.first.ref);
      final revoking = adapter.revoke();
      pending.complete();
      transport.pendingRead = null;

      expect(_failure(await reading), isA<LegacyRescuePinUnavailableFailure>());
      _value(await revoking);

      // The inventory the stale read saw was never cached: the reopened
      // session is not authorized and refuses to serve anything yet.
      final reopened = await admitted(adapter);
      expect(
        _failure(await adapter.readSecret(reopened.wallets.first.ref)),
        isA<LegacyRescuePinUnavailableFailure>(),
      );
      _value(await adapter.authorize('1234'));
      expect(
        _value(await adapter.readSecret(reopened.wallets.first.ref)).isCurrent,
        isTrue,
      );
    });
  });

  group('revocation while a native read runs', () {
    test(
      'revoking sends the native lock while a read is still suspended',
      () async {
        final transport = FakeLegacyRescueTransport()
          ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
        final adapter = adapterFor(transport);
        final ready = await authorized(adapter);

        final pending = Completer<void>();
        transport.pendingRead = pending;
        final reading = adapter.readSecret(ready.wallets.first.ref);
        await pumpEventQueue();
        expect(transport.calls.last, 'readSeeds');

        final revoking = adapter.revoke();
        await pumpEventQueue();

        expect(
          transport.calls.last,
          'lock',
          reason:
              'the native revocation is not queued behind the suspended '
              'read it must interrupt',
        );

        pending.complete();
        expect(
          _failure(await reading),
          isA<LegacyRescuePinUnavailableFailure>(),
        );
        _value(await revoking);
      },
    );

    test(
      'no rescue reopens before the revoked session confirms its close',
      () async {
        final inner = FakeLegacyRescueTransport()
          ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
        final transport = _HeldLockTransport(inner);
        final adapter = adapterFor(transport);
        final ready = await authorized(adapter);

        final pending = Completer<void>();
        inner.pendingRead = pending;
        final reading = adapter.readSecret(ready.wallets.first.ref);
        await pumpEventQueue();

        final revoking = adapter.revoke();
        await pumpEventQueue();
        expect(transport.lockCalls, 1, reason: 'the lock starts at revoke');

        // A re-inspection queues behind the read. Once the read settles it must
        // still wait for a native close nobody has confirmed yet.
        final recheck = adapter.inspect();
        pending.complete();
        await pumpEventQueue();
        expect(
          _failure(await reading),
          isA<LegacyRescuePinUnavailableFailure>(),
        );
        await pumpEventQueue();

        expect(
          inner.calls.where((call) => call == 'inspect'),
          hasLength(1),
          reason: 'no new rescue opens while the old grant may still be live',
        );
        expect(inner.calls.where((call) => call == 'prepare'), hasLength(1));

        transport.releaseLock();
        final reopened = _ready(_value(await recheck));
        _value(await revoking);

        expect(reopened.pinRequired, isTrue);
        expect(inner.calls.where((call) => call == 'inspect'), hasLength(2));
        expect(inner.calls.where((call) => call == 'prepare'), hasLength(2));
      },
    );
  });

  group('revocation while the inspection is suspended', () {
    test('a revoke during the native classification cancels the open before it '
        'prepares the store', () async {
      final transport = FakeLegacyRescueTransport()
        ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
      final gate = Completer<void>();
      transport.pendingInspection = gate;
      // The real opener, the real rescue and the real native seam: only the
      // transport is scripted, so the adapter's cancellation predicate and
      // the package's check between inspection and preparation both run.
      final adapter = adapterFor(transport);

      final inspecting = adapter.inspect();
      await pumpEventQueue();
      expect(transport.calls, ['inspect']);

      // The screen ends while the native classification is still suspended.
      final revoking = adapter.revoke();
      await pumpEventQueue();
      expect(transport.calls, [
        'inspect',
      ], reason: 'an inspection in flight has no preparation to lock yet');

      gate.complete();

      expect(
        _failure(await inspecting),
        isA<LegacyRescueStoreAmbiguousFailure>(),
        reason: 'the store is not the one this session was inspecting',
      );
      _value(await revoking);
      expect(
        transport.calls,
        ['inspect'],
        reason:
            'the opening was stopped before preparation, so the store was '
            'neither prepared nor granted',
      );
      expect(transport.grants, isEmpty);
      expect(transport.pins, isEmpty);
    });
  });

  group('revocation while the preparation is suspended', () {
    test('a revoke locks the preparation its opening already submitted', () async {
      final transport = FakeLegacyRescueTransport()
        ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
      final gate = Completer<void>();
      transport.pendingPreparation = gate;
      final adapter = adapterFor(transport);

      final inspecting = adapter.inspect();
      await pumpEventQueue();
      expect(transport.calls, [
        'inspect',
        'prepare',
      ], reason: 'the preparation was submitted before the lock landed');

      // The screen goes away while the native read of the historical PIN
      // state is still running.
      final revoking = adapter.revoke();
      await pumpEventQueue();

      expect(
        transport.calls.last,
        'lock',
        reason:
            'the opening owns the engine even though no rescue exists yet: '
            'its preparation is locked on the same engine, not only Dart-side',
      );
      expect(transport.calls.where((call) => call == 'lock'), hasLength(1));

      gate.complete();

      expect(
        _failure(await inspecting),
        isA<LegacyRescueStoreAmbiguousFailure>(),
      );
      _value(await revoking);
      // The stale success is never adopted: no grant and no PIN.
      expect(transport.grants, isEmpty);
      expect(transport.pins, isEmpty);

      // Coming back to the foreground admits the store exactly once more.
      final reopened = await admitted(adapter);
      expect(reopened.wallets.single.isReadable, isTrue);
      expect(transport.calls, [
        'inspect',
        'prepare',
        'lock',
        'inspect',
        'prepare',
      ]);
    });

    test(
      'no fresh admission opens the engine until that lock is confirmed',
      () async {
        final inner = FakeLegacyRescueTransport()
          ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
        final transport = _HeldLockTransport(inner);
        final adapter = adapterFor(transport);
        final preparing = Completer<void>();
        inner.pendingPreparation = preparing;
        final inspecting = adapter.inspect();
        await pumpEventQueue();
        expect(inner.calls, ['inspect', 'prepare']);

        final revoking = adapter.revoke();
        await pumpEventQueue();
        expect(transport.lockCalls, 1, reason: 'the lock starts at revoke');

        // The resumed screen asks for a fresh admission while the cancelled
        // preparation and its lock are both outstanding.
        final resumed = adapter.inspect();
        await pumpEventQueue();
        expect(
          inner.calls.where((call) => call == 'inspect'),
          hasLength(1),
          reason: 'the engine is not reopened before the old lock confirms',
        );

        // The cancelled preparation answers successfully after the lock was
        // sent. That success belongs to nobody.
        preparing.complete();
        await pumpEventQueue();
        expect(
          _failure(await inspecting),
          isA<LegacyRescueStoreAmbiguousFailure>(),
        );
        await pumpEventQueue();
        expect(
          inner.calls.where((call) => call == 'prepare'),
          hasLength(1),
          reason: 'a success that settles after the lock is never adopted',
        );
        expect(
          inner.calls.where((call) => call == 'inspect'),
          hasLength(1),
          reason: 'and it starts no admission of its own',
        );

        transport.releaseLock();

        final reopened = _ready(_value(await resumed));
        _value(await revoking);

        expect(reopened.wallets.single.isReadable, isTrue);
        expect(
          inner.calls.where((call) => call == 'inspect'),
          hasLength(2),
          reason: 'the fresh admission inspects exactly once',
        );
        expect(
          inner.calls.where((call) => call == 'prepare'),
          hasLength(2),
          reason: 'and prepares exactly once',
        );
      },
    );

    test(
      'a lock the engine refused is retried before the store reopens',
      () async {
        final inner = FakeLegacyRescueTransport()
          ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
        final transport = _LockFailingTransport(inner);
        final adapter = adapterFor(transport);
        final preparing = Completer<void>();
        inner.pendingPreparation = preparing;
        final inspecting = adapter.inspect();
        await pumpEventQueue();
        expect(inner.calls, ['inspect', 'prepare']);

        expect(
          _failure(await adapter.revoke()),
          isA<LegacyRescueUnexpectedFailure>(),
        );

        preparing.complete();
        expect(
          _failure(await inspecting),
          isA<LegacyRescueStoreAmbiguousFailure>(),
        );

        // The old engine is not read again while its lock is unconfirmed.
        expect(
          _failure(await adapter.inspect()),
          isA<LegacyRescueStoreAmbiguousFailure>(),
          reason: 'a ticket that may still be live is not prepared over',
        );
        expect(inner.calls.where((call) => call == 'inspect'), hasLength(1));

        transport.failLock = false;
        final reopened = await admitted(adapter);

        expect(reopened.wallets.single.isReadable, isTrue);
        expect(inner.calls, [
          'inspect',
          'prepare',
          'lock',
          'inspect',
          'prepare',
        ], reason: 'the refused lock is retried before the store reopens');
      },
    );
  });

  group('work submitted before a revoke', () {
    /// A prepared store without a PIN, already admitted, plus one suspended
    /// native read: the state from which a queued request can be overtaken by
    /// the close.
    Future<
      (
        LegacyRescueAdapter,
        FakeLegacyRescueTransport,
        LegacyRescueReady,
        Completer<void>,
        Future<Result<LegacyRescueSecret, LegacyRescueFailure>>,
      )
    >
    suspendedRead() async {
      final transport = FakeLegacyRescueTransport()
        ..preparation = const LegacyPreparation(
          format: LegacyStoreFormat.cbc,
          pinRequired: false,
          seedCount: 1,
          retryAfter: Duration.zero,
        )
        ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
      final adapter = adapterFor(transport);
      final ready = await admitted(adapter);

      final pending = Completer<void>();
      transport.pendingRead = pending;
      final reading = adapter.readSecret(ready.wallets.single.ref);
      await pumpEventQueue();
      expect(transport.calls.last, 'readSeeds');
      expect(transport.grants, hasLength(1), reason: 'the first read holds it');

      return (adapter, transport, ready, pending, reading);
    }

    test(
      'a second read submitted before the revoke never reaches the engine',
      () async {
        final (adapter, transport, ready, pending, reading) =
            await suspendedRead();

        // Submitted while the first native read is suspended: this one waits in
        // the queue, not in the engine.
        final second = adapter.readSecret(ready.wallets.single.ref);

        final revoking = adapter.revoke();
        await pumpEventQueue();
        expect(transport.calls.last, 'lock');

        pending.complete();
        final before = transport.calls.length;
        expect(
          _failure(await reading),
          isA<LegacyRescuePinUnavailableFailure>(),
        );
        _value(await revoking);

        // The queued read settles after the close. It must not adopt the newer
        // generation: no reopen, no prepare, no authorize and no read.
        expect(
          _failure(await second),
          isA<LegacyRescuePinUnavailableFailure>(),
        );
        expect(
          transport.calls.sublist(before),
          isEmpty,
          reason: 'a read submitted before the revoke never reopens the store',
        );
        expect(
          transport.grants,
          hasLength(1),
          reason: 'no new grant was minted',
        );
        expect(transport.pins, <String>[
          '',
        ], reason: 'no new authorization ran for the queued read');
      },
    );

    test(
      'a re-inspection submitted before the revoke never reopens the store',
      () async {
        final (adapter, transport, _, pending, reading) = await suspendedRead();

        final recheck = adapter.inspect();
        final revoking = adapter.revoke();
        await pumpEventQueue();
        expect(transport.calls.last, 'lock');

        pending.complete();
        final before = transport.calls.length;
        expect(
          _failure(await reading),
          isA<LegacyRescuePinUnavailableFailure>(),
        );
        _value(await revoking);

        expect(
          _failure(await recheck),
          isA<LegacyRescueStoreAmbiguousFailure>(),
        );
        expect(
          transport.calls.sublist(before),
          isEmpty,
          reason: 'no inspect, prepare, authorize or read reaches the engine',
        );
      },
    );

    test(
      'an authorization submitted before the revoke never reaches the engine',
      () async {
        final (adapter, transport, _, pending, reading) = await suspendedRead();

        final queued = adapter.authorize('1234');
        final revoking = adapter.revoke();
        await pumpEventQueue();
        expect(transport.calls.last, 'lock');

        pending.complete();
        final before = transport.calls.length;
        expect(
          _failure(await reading),
          isA<LegacyRescuePinUnavailableFailure>(),
        );
        _value(await revoking);

        expect(
          _failure(await queued),
          isA<LegacyRescuePinUnavailableFailure>(),
        );
        expect(
          transport.calls.sublist(before),
          isEmpty,
          reason: 'no open or authorize runs for a request the revoke overtook',
        );
        expect(transport.pins, <String>[
          '',
        ], reason: 'the queued PIN was never presented to the engine');
      },
    );
  });

  group('a second lock during the close confirmation', () {
    test(
      'a re-inspection waiting on the close never inspects or prepares',
      () async {
        final inner = FakeLegacyRescueTransport()
          ..preparation = const LegacyPreparation(
            format: LegacyStoreFormat.cbc,
            pinRequired: false,
            seedCount: 1,
            retryAfter: Duration.zero,
          )
          ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
        final transport = _HeldLockTransport(inner);
        final adapter = adapterFor(transport);
        final ready = await admitted(adapter);
        expect(ready.pinRequired, isFalse);

        // The first lock detaches the session; its native close is held, so
        // the engine is not yet confirmed free.
        final closing = adapter.revoke();
        await pumpEventQueue();
        expect(transport.lockCalls, 1, reason: 'the lock starts at revoke');

        // The resumed view asks for a re-inspection: it is submitted after the
        // lock and waits on the close confirmation.
        final recheck = adapter.inspect();
        await pumpEventQueue();

        // The app locks a second time while that confirmation is still pending.
        final second = adapter.revoke();
        await pumpEventQueue();

        transport.releaseLock();
        _value(await closing);
        _value(await second);

        expect(
          _failure(await recheck),
          isA<LegacyRescueStoreAmbiguousFailure>(),
        );
        expect(
          inner.calls.where((call) => call == 'inspect'),
          hasLength(1),
          reason: 'the ended session never inspects the store again',
        );
        expect(
          inner.calls.where((call) => call == 'prepare'),
          hasLength(1),
          reason: 'the ended session never prepares the store again',
        );
      },
    );
  });

  group('session recovery', () {
    test(
      'a store without a PIN reopens and authorizes itself after a revoke',
      () async {
        final transport = FakeLegacyRescueTransport()
          ..preparation = const LegacyPreparation(
            format: LegacyStoreFormat.cbc,
            pinRequired: false,
            seedCount: 1,
            retryAfter: Duration.zero,
          )
          ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
        final adapter = adapterFor(transport);
        final ready = await admitted(adapter);
        _value(await adapter.revoke());

        final secret = _value(
          await adapter.readSecret(ready.wallets.first.ref),
        );

        expect(secret.isCurrent, isTrue);
        expect(transport.pins, ['']);
        expect(
          transport.calls.where((call) => call == 'inspect'),
          hasLength(2),
        );

        final reopened = await admitted(adapter);
        expect(reopened.wallets.single.isReadable, isTrue);
      },
    );

    test(
      'an unconfirmed native close is retried before a new rescue opens',
      () async {
        final inner = FakeLegacyRescueTransport()
          ..seeds = {'seed_${fingerprintOfWords(words)}': mnemonicValue(words)};
        final transport = _LockFailingTransport(inner);
        final adapter = adapterFor(transport);
        await admitted(adapter);
        await adapter.authorize('1234');

        expect(
          _failure(await adapter.revoke()),
          isA<LegacyRescueUnexpectedFailure>(),
        );

        // The old grant is retried first, then the new rescue opens. Two live
        // grants never share one engine.
        transport.failLock = false;
        final before = inner.calls.length;
        final reopened = await admitted(adapter);

        expect(reopened.wallets, hasLength(1));
        expect(inner.calls.sublist(before), ['lock', 'inspect', 'prepare']);
      },
    );
  });

  group('re-inspecting a prepared store', () {
    /// A prepared store the first admission never read: the state from which an
    /// uninformed "check storage again" could confirm metadata alone.
    Map<String, String> oneSeed() => {
      'seed_${fingerprintOfWords(words)}': mnemonicValue(words),
    };

    test(
      'a store without a PIN is read again instead of answered from admission',
      () async {
        final transport = FakeLegacyRescueTransport()
          ..preparation = const LegacyPreparation(
            format: LegacyStoreFormat.cbc,
            pinRequired: false,
            seedCount: 1,
            retryAfter: Duration.zero,
          )
          ..seeds = oneSeed();
        final adapter = adapterFor(transport);
        await admitted(adapter);
        expect(transport.calls, ['inspect', 'prepare']);
        expect(transport.pins, isEmpty);

        final rechecked = _ready(
          _value<LegacyRescueAdmission>(await adapter.inspect()),
        );

        expect(rechecked.pinRequired, isFalse);
        expect(rechecked.wallets.single.isReadable, isTrue);
        expect(
          transport.calls,
          [
            'inspect',
            'prepare',
            'lock',
            'inspect',
            'prepare',
            'authorize',
            'readSeeds',
          ],
          reason:
              'the prepared session is closed and the store physically read '
              'again; only the admission metadata would prove nothing',
        );
        expect(transport.pins, ['']);
      },
    );

    test('a PIN gate is re-opened without spending an attempt', () async {
      final transport = FakeLegacyRescueTransport()..seeds = oneSeed();
      final adapter = adapterFor(transport);
      await admitted(adapter);

      final rechecked = await admitted(adapter);

      expect(rechecked.pinRequired, isTrue);
      expect(rechecked.wallets.single.isReadable, isTrue);
      expect(
        transport.calls,
        ['inspect', 'prepare', 'lock', 'inspect', 'prepare'],
        reason:
            'a store prepared but never authorized is read physically too, '
            'and no PIN is presented for it',
      );
      expect(transport.pins, isEmpty);
    });

    test('a store that disappeared is never confirmed as present', () async {
      const shapes = [
        (
          inspection: LegacyInspection(
            format: LegacyStoreFormat.empty,
            sourcePresent: false,
            priorStoreHint: true,
          ),
          cause: LegacyRescueBlockedCause.storeMissing,
        ),
        (
          inspection: LegacyInspection(
            format: LegacyStoreFormat.mixed,
            sourcePresent: true,
            priorStoreHint: true,
          ),
          cause: LegacyRescueBlockedCause.storeAmbiguous,
        ),
      ];
      for (final shape in shapes) {
        final transport = FakeLegacyRescueTransport()..seeds = oneSeed();
        final adapter = adapterFor(transport);
        await admitted(adapter);

        transport.inspection = shape.inspection;
        final rechecked = _value<LegacyRescueAdmission>(
          await adapter.inspect(),
        );

        expect(
          rechecked,
          isA<LegacyRescueBlocked>(),
          reason: '${shape.inspection.format}',
        );
        expect((rechecked as LegacyRescueBlocked).cause, shape.cause);
        expect(
          transport.calls.where(
            (call) => call == 'authorize' || call == 'readSeeds',
          ),
          isEmpty,
          reason:
              'a store that is no longer there authorizes and reads nothing',
        );
      }
    });

    test('a prepared store with no trace left fails closed', () async {
      final transport = FakeLegacyRescueTransport()..seeds = oneSeed();
      final adapter = adapterFor(transport);
      await admitted(adapter);

      // The native probe now classifies a fresh install. A store this adapter
      // prepared cannot have become one, so this is not the normal flow
      // continuing.
      transport.inspection = const LegacyInspection(
        format: LegacyStoreFormat.empty,
        sourcePresent: false,
        priorStoreHint: false,
      );

      expect(
        _failure(await adapter.inspect()),
        isA<LegacyRescueStoreAmbiguousFailure>(),
      );
      expect(
        transport.calls.where(
          (call) => call == 'authorize' || call == 'readSeeds',
        ),
        isEmpty,
      );
    });

    test('an unconfirmed close never opens the store again', () async {
      final inner = FakeLegacyRescueTransport()
        ..preparation = const LegacyPreparation(
          format: LegacyStoreFormat.cbc,
          pinRequired: false,
          seedCount: 1,
          retryAfter: Duration.zero,
        )
        ..seeds = oneSeed();
      final transport = _LockFailingTransport(inner);
      final adapter = adapterFor(transport);
      await admitted(adapter);

      expect(
        _failure(await adapter.inspect()),
        isA<LegacyRescueStoreAmbiguousFailure>(),
        reason: 'a grant that may still be live is not read over',
      );
      expect(inner.calls.where((call) => call == 'inspect'), hasLength(1));
      expect(inner.calls.where((call) => call == 'prepare'), hasLength(1));
      expect(inner.pins, isEmpty);

      // Once the engine confirms the close, the same re-check reads the store.
      transport.failLock = false;
      final before = inner.calls.length;
      final reopened = await admitted(adapter);

      expect(reopened.wallets.single.isReadable, isTrue);
      expect(inner.calls.sublist(before), [
        'lock',
        'inspect',
        'prepare',
        'authorize',
        'readSeeds',
      ]);
    });

    test('a lock during the close prevents the new preparation', () async {
      final inner = FakeLegacyRescueTransport()
        ..preparation = const LegacyPreparation(
          format: LegacyStoreFormat.cbc,
          pinRequired: false,
          seedCount: 1,
          retryAfter: Duration.zero,
        )
        ..seeds = oneSeed();
      final transport = _HeldLockTransport(inner);
      final adapter = adapterFor(transport);
      await admitted(adapter);

      final recheck = adapter.inspect();
      await pumpEventQueue();
      expect(
        transport.lockCalls,
        1,
        reason: 'the prepared session is closed before the store is read again',
      );

      final revoking = adapter.revoke();
      await pumpEventQueue();

      transport.releaseLock();
      _value(await revoking);

      expect(_failure(await recheck), isA<LegacyRescueStoreAmbiguousFailure>());
      expect(
        inner.calls,
        ['inspect', 'prepare', 'lock'],
        reason:
            'the session ended by the lock neither inspects nor prepares again',
      );
      expect(inner.pins, isEmpty);
    });
  });
}

T _value<T>(Result<T, LegacyRescueFailure> result) => result.fold(
  (value) => value,
  (failure) => fail('unexpected failure ${failure.runtimeType}'),
);

LegacyRescueFailure _failure<T>(Result<T, LegacyRescueFailure> result) =>
    result.fold(
      (value) => fail('unexpected value ${value.runtimeType}'),
      (failure) => failure,
    );

LegacyRescueReady _ready(LegacyRescueAdmission admission) =>
    switch (admission) {
      final LegacyRescueReady ready => ready,
      _ => fail('unexpected admission ${admission.runtimeType}'),
    };

void _secretOk(Result<void, secrets.LegacyRescueFailure> result) => result.fold(
  (_) {},
  (failure) => fail('unexpected failure ${failure.runtimeType}'),
);

/// Delegates to the scripted transport, and can hold the native lock open.
final class _HeldLockTransport implements LegacyRescueTransport {
  _HeldLockTransport(this.inner);

  final FakeLegacyRescueTransport inner;
  final Completer<void> _release = Completer<void>();
  int lockCalls = 0;

  void releaseLock() => _release.complete();

  @override
  Future<LegacyInspection> inspect() => inner.inspect();

  @override
  Future<LegacyPreparation> prepare() => inner.prepare();

  @override
  Future<LegacyAuthorization> authorize(String pin) => inner.authorize(pin);

  @override
  Future<LegacySeedInventory> readSeeds(String grant) => inner.readSeeds(grant);

  @override
  Future<void> lock() async {
    lockCalls++;
    await _release.future;
    await inner.lock();
  }
}

/// Delegates to the scripted transport, and can refuse the native lock.
final class _LockFailingTransport implements LegacyRescueTransport {
  _LockFailingTransport(this.inner);

  final FakeLegacyRescueTransport inner;
  bool failLock = true;

  @override
  Future<LegacyInspection> inspect() => inner.inspect();

  @override
  Future<LegacyPreparation> prepare() => inner.prepare();

  @override
  Future<LegacyAuthorization> authorize(String pin) => inner.authorize(pin);

  @override
  Future<LegacySeedInventory> readSeeds(String grant) => inner.readSeeds(grant);

  @override
  Future<void> lock() async {
    if (failLock) throw Exception('lock refused');
    await inner.lock();
  }
}
