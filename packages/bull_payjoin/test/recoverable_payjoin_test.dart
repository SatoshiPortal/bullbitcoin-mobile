import 'dart:async';

import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:test/test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

class _MockPayjoinLifecycle extends Mock implements PayjoinLifecycle {}

class _MockPayjoinSender extends Mock implements PayjoinSender {}

class _MockPayjoinReceiver extends Mock implements PayjoinReceiver {}

class _MockPayjoinSessions extends Mock implements PayjoinSessions {}

class _MockPayjoinPolicy extends Mock implements PayjoinPolicyAccess {}

class _MockPayjoinDiagnostics extends Mock implements PayjoinDiagnostics {}

void main() {
  late _MockPayjoinLifecycle lifecycle;
  late _MockPayjoinSessions sessions;
  late Completer<void> resumed;

  setUp(() {
    lifecycle = _MockPayjoinLifecycle();
    sessions = _MockPayjoinSessions();
    resumed = Completer<void>();
    when(() => lifecycle.payjoin).thenReturn(
      Payjoin(
        sender: _MockPayjoinSender(),
        receiver: _MockPayjoinReceiver(),
        sessions: sessions,
        policy: _MockPayjoinPolicy(),
        diagnostics: _MockPayjoinDiagnostics(),
      ),
    );
    // Resuming replays sessions over the network (rebroadcasts included), so a
    // role call must never be made to wait on it.
    when(() => lifecycle.resume()).thenAnswer((_) async {
      await resumed.future;
      return const Ok<void, PayjoinFailure>(null);
    });
    when(() => lifecycle.dispose()).thenAnswer((_) async {});
    when(() => sessions.reservedOutpoints(network: BitcoinNetwork.testnet))
        .thenAnswer((_) async => const Ok(<Outpoint>{}));
  });

  group('storage readiness', () {
    test(
      'an active lifecycle does not wait for or start a storage open',
      () async {
        var opens = 0;
        final runtime = RecoverablePayjoin(() async {
          opens++;
          return Ok(lifecycle);
        });
        addTearDown(runtime.dispose);

        await runtime.untilReopened();
        expect(opens, 0);
      },
    );

    test('only a real reopen releases waiters after suspension', () async {
      final stop = Completer<void>();
      when(() => lifecycle.dispose()).thenAnswer((_) => stop.future);
      final runtime = RecoverablePayjoin(() async => Ok(lifecycle));
      addTearDown(runtime.dispose);
      addTearDown(() {
        if (!stop.isCompleted) stop.complete();
      });
      final injected = runtime.payjoin.sessions;
      const network = BitcoinNetwork.testnet;
      expect(await injected.reservedOutpoints(network: network), isA<Ok>());

      final stopping = runtime.suspend();
      var ready = false;
      final waiting = runtime.untilReopened().then((_) => ready = true);
      runtime.reopen();
      await pumpEventQueue();
      expect(ready, isFalse);
      expect(await injected.reservedOutpoints(network: network), isA<Err>());

      stop.complete();
      await stopping;
      expect(ready, isFalse);
      runtime.reopen();
      await waiting;
      await runtime.untilReopened();
      expect(ready, isTrue);
      expect(await injected.reservedOutpoints(network: network), isA<Ok>());
    });

    test(
      'disposal releases existing and future waiters before drain',
      () async {
        final stop = Completer<void>();
        when(() => lifecycle.dispose()).thenAnswer((_) => stop.future);
        final runtime = RecoverablePayjoin(() async => Ok(lifecycle));
        addTearDown(() {
          if (!stop.isCompleted) stop.complete();
          return runtime.dispose();
        });
        const network = BitcoinNetwork.testnet;
        final injected = runtime.payjoin.sessions;
        expect(await injected.reservedOutpoints(network: network), isA<Ok>());

        final stopping = runtime.suspend();
        final waiting = runtime.untilReopened();
        await pumpEventQueue();
        final disposing = runtime.dispose();
        await waiting;
        await runtime.untilReopened();
        expect(stop.isCompleted, isFalse);
        expect(await injected.reservedOutpoints(network: network), isA<Err>());
        stop.complete();
        await stopping;
        await disposing;
      },
    );

    test('a throwing stop releases existing and future waiters', () async {
      final stop = Completer<void>();
      when(() => lifecycle.dispose()).thenAnswer((_) => stop.future);
      final runtime = RecoverablePayjoin(() async => Ok(lifecycle));
      addTearDown(runtime.dispose);
      final injected = runtime.payjoin.sessions;
      const network = BitcoinNetwork.testnet;
      expect(await injected.reservedOutpoints(network: network), isA<Ok>());

      final stopping = runtime.suspend();
      final failure = expectLater(stopping, throwsStateError);
      final waiting = runtime.untilReopened();
      await pumpEventQueue();
      stop.completeError(StateError('Storage stop failed'));
      await failure;
      await waiting;
      await runtime.untilReopened();
      expect(await injected.reservedOutpoints(network: network), isA<Err>());
    });
  });

  test('a role call issued before startup finished waits for the open', () async {
    final opening = Completer<Result<PayjoinLifecycle, PayjoinFailure>>();
    final runtime = RecoverablePayjoin(() => opening.future);
    addTearDown(() {
      if (!resumed.isCompleted) resumed.complete();
      return runtime.dispose();
    });
    unawaited(runtime.resume());

    final reserved = runtime.payjoin.sessions.reservedOutpoints(
      network: BitcoinNetwork.testnet,
    );
    opening.complete(Ok(lifecycle));

    // Answering with the fail-closed Err here would strand every Bitcoin send:
    // PrepareBitcoinSendUsecase turns it into a build failure.
    expect(await reserved, isA<Ok<Set<Outpoint>, PayjoinFailure>>());
    // And the answer came from the open alone — the slow session resume is
    // still in flight.
    expect(resumed.isCompleted, isFalse);
  });

  test('roles stay fail-closed while the storage cannot be opened', () async {
    final runtime = RecoverablePayjoin(
      () async => const Err<PayjoinLifecycle, PayjoinFailure>(
        PayjoinStorageFailure('database locked'),
      ),
    );
    addTearDown(runtime.dispose);

    expect(await runtime.resume(), isA<Err<void, PayjoinFailure>>());
    // Never an invented empty set: those outpoints may be reserved by a
    // session this build cannot read.
    expect(
      await runtime.payjoin.sessions.reservedOutpoints(
        network: BitcoinNetwork.testnet,
      ),
      isA<Err<Set<Outpoint>, PayjoinFailure>>(),
    );
  });

  test('a failed open is retried on resume, not on every role call', () async {
    var attempts = 0;
    final runtime = RecoverablePayjoin(() async {
      attempts++;
      if (attempts == 1) {
        return const Err<PayjoinLifecycle, PayjoinFailure>(
          PayjoinStorageFailure('database locked'),
        );
      }
      return Ok(lifecycle);
    });
    addTearDown(() {
      if (!resumed.isCompleted) resumed.complete();
      return runtime.dispose();
    });
    final injectedSessions = runtime.payjoin.sessions;

    expect(await runtime.resume(), isA<Err<void, PayjoinFailure>>());
    expect(
      await injectedSessions.reservedOutpoints(network: BitcoinNetwork.testnet),
      isA<Err>(),
    );
    expect(attempts, 1, reason: 'a role call must not hammer a failed open');

    unawaited(runtime.resume());
    await pumpEventQueue();

    // The reference features were injected with at startup recovers in place.
    expect(runtime.payjoin.sessions, same(injectedSessions));
    expect(
      await injectedSessions.reservedOutpoints(network: BitcoinNetwork.testnet),
      isA<Ok>(),
    );
    expect(attempts, 2);
  });

  test('concurrent resumes open the storage once', () async {
    var attempts = 0;
    final opening = Completer<Result<PayjoinLifecycle, PayjoinFailure>>();
    final runtime = RecoverablePayjoin(() {
      attempts++;
      return opening.future;
    });
    addTearDown(() {
      if (!resumed.isCompleted) resumed.complete();
      return runtime.dispose();
    });

    final first = runtime.resume();
    final second = runtime.resume();
    opening.complete(Ok(lifecycle));
    resumed.complete();

    expect(await first, isA<Ok<void, PayjoinFailure>>());
    expect(await second, isA<Ok<void, PayjoinFailure>>());
    expect(attempts, 1);
    verify(() => lifecycle.resume()).called(1);
  });

  test(
    'suspend closes the open storage, refuses roles and resume until reopened',
    () async {
      var opens = 0;
      final runtime = RecoverablePayjoin(() async {
        opens++;
        return Ok(lifecycle);
      });
      addTearDown(runtime.dispose);
      expect(
        await runtime.payjoin.sessions.reservedOutpoints(
          network: BitcoinNetwork.testnet,
        ),
        isA<Ok>(),
      );

      final stopGate = Completer<void>();
      when(() => lifecycle.dispose()).thenAnswer((_) => stopGate.future);
      var confirmed = false;
      final suspending = runtime.suspend().whenComplete(() => confirmed = true);

      expect(
        await runtime.payjoin.sessions.reservedOutpoints(
          network: BitcoinNetwork.testnet,
        ),
        isA<Err>(),
        reason: 'revoked before the stop is confirmed',
      );
      expect(await runtime.resume(), isA<Err>());
      runtime.reopen();
      expect(
        await runtime.resume(),
        isA<Err>(),
        reason: 'stop not confirmed yet',
      );
      await Future<void>.delayed(Duration.zero);
      expect(confirmed, isFalse);
      expect(opens, 1, reason: 'no second instance beside the closing one');

      stopGate.complete();
      await suspending;
      verify(() => lifecycle.dispose()).called(1);

      runtime.reopen();
      resumed.complete();
      expect(await runtime.resume(), isA<Ok>());
      expect(opens, 2);
      expect(
        await runtime.payjoin.sessions.reservedOutpoints(
          network: BitcoinNetwork.testnet,
        ),
        isA<Ok>(),
      );
    },
  );

  test(
    'suspending while the storage opens disposes what it produced',
    () async {
      final opening = Completer<Result<PayjoinLifecycle, PayjoinFailure>>();
      final runtime = RecoverablePayjoin(() => opening.future);
      addTearDown(runtime.dispose);
      final call = runtime.payjoin.sessions.reservedOutpoints(
        network: BitcoinNetwork.testnet,
      );
      final suspending = runtime.suspend();
      opening.complete(Ok(lifecycle));
      await suspending;
      expect(await call, isA<Err>());
      verify(() => lifecycle.dispose()).called(1);
    },
  );

  group('suspension generations', () {
    late _MockPayjoinSender sender;
    late _MockPayjoinLifecycle engine;
    const engineResult = PayjoinUnexpectedFailure('the engine answered');

    setUp(() {
      sender = _MockPayjoinSender();
      engine = _MockPayjoinLifecycle();
      when(() => engine.payjoin).thenReturn(
        Payjoin(
          sender: sender,
          receiver: _MockPayjoinReceiver(),
          sessions: sessions,
          policy: _MockPayjoinPolicy(),
          diagnostics: _MockPayjoinDiagnostics(),
        ),
      );
      when(() => engine.resume())
          .thenAnswer((_) async => const Ok<void, PayjoinFailure>(null));
      when(() => engine.dispose()).thenAnswer((_) async {});
    });

    test('a resume held on the open does not resume after a lock', () async {
      final opening = Completer<Result<PayjoinLifecycle, PayjoinFailure>>();
      var opens = 0;
      final runtime = RecoverablePayjoin(() {
        opens++;
        return opening.future;
      });
      addTearDown(runtime.dispose);

      final resuming = runtime.resume();
      await Future<void>.delayed(Duration.zero);
      final suspending = runtime.suspend();
      opening.complete(Ok(engine));

      expect(await resuming, isA<Err>());
      await suspending;
      verifyNever(() => engine.resume());
      expect(opens, 1);
    });

    test(
      'a role call held on the open never reaches the engine after a lock',
      () async {
        final opening = Completer<Result<PayjoinLifecycle, PayjoinFailure>>();
        final runtime = RecoverablePayjoin(() => opening.future);
        addTearDown(runtime.dispose);

        final call = runtime.payjoin.sessions.reservedOutpoints(
          network: BitcoinNetwork.testnet,
        );
        await Future<void>.delayed(Duration.zero);
        final suspending = runtime.suspend();
        opening.complete(Ok(engine));

        expect(await call, isA<Err>());
        await suspending;
        verifyNever(
          () => sessions.reservedOutpoints(network: BitcoinNetwork.testnet),
        );
        expect(
          await runtime.payjoin.sessions.reservedOutpoints(
            network: BitcoinNetwork.testnet,
          ),
          isA<Err>(),
          reason: 'no delegate of the revoked generation is reinstalled',
        );
      },
    );

    test(
      'a broadcast already admitted returns its real result and holds the stop',
      () async {
        var opens = 0;
        final runtime = RecoverablePayjoin(() async {
          opens++;
          return Ok(engine);
        });
        addTearDown(runtime.dispose);
        expect(
          await runtime.payjoin.sessions.reservedOutpoints(
            network: BitcoinNetwork.testnet,
          ),
          isA<Ok>(),
        );
        final inEngine = Completer<Result<PayjoinSession, PayjoinFailure>>();
        when(() => sender.broadcastOriginal('s'))
            .thenAnswer((_) => inEngine.future);

        final broadcast = runtime.payjoin.sender.broadcastOriginal('s');
        await Future<void>.delayed(Duration.zero);
        verify(() => sender.broadcastOriginal('s')).called(1);

        var confirmed = false;
        final suspending = runtime.suspend().whenComplete(
          () => confirmed = true,
        );
        await Future<void>.delayed(Duration.zero);
        expect(confirmed, isFalse, reason: 'the effect is still running');
        verifyNever(() => engine.dispose());
        runtime.reopen();
        expect(
          await runtime.resume(),
          isA<Err>(),
          reason: 'no second instance yet',
        );
        expect(opens, 1);

        inEngine.complete(const Err(engineResult));
        final result = await broadcast;
        expect((result as Err).failure, same(engineResult));
        await suspending;
        verify(() => engine.dispose()).called(1);

        runtime.reopen();
        resumed.complete();
        expect(await runtime.resume(), isA<Ok>());
        expect(opens, 2);
      },
    );

    test('a broadcast not yet admitted is blocked by the lock', () async {
      final opening = Completer<Result<PayjoinLifecycle, PayjoinFailure>>();
      final runtime = RecoverablePayjoin(() => opening.future);
      addTearDown(runtime.dispose);

      final broadcast = runtime.payjoin.sender.broadcastOriginal('s');
      await Future<void>.delayed(Duration.zero);
      final suspending = runtime.suspend();
      opening.complete(Ok(engine));

      expect(await broadcast, isA<Err>());
      await suspending;
      verifyNever(() => sender.broadcastOriginal(any()));
    });

    test(
      'a new sensitive call after the lock is refused before any await',
      () async {
        final runtime = RecoverablePayjoin(() async => Ok(engine));
        addTearDown(runtime.dispose);
        expect(
          await runtime.payjoin.sessions.reservedOutpoints(
            network: BitcoinNetwork.testnet,
          ),
          isA<Ok>(),
        );
        final suspending = runtime.suspend();
        final late = runtime.payjoin.sender.broadcastOriginal('s');
        expect(await late, isA<Err>());
        await suspending;
        verifyNever(() => sender.broadcastOriginal(any()));
      },
    );
  });
}
