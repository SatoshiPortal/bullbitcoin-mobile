import 'dart:async';
import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/src/data/swap_integrations.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/domain/swap_resolver.dart';
import 'package:swaps/src/domain/swap_store.dart';
import 'package:swaps/src/domain/swap_watcher.dart';
import 'package:swaps/src/log.dart';
import 'package:test/test.dart';

class _MockSwapStore extends Mock implements SwapStore {}

class _MockSwapResolver extends Mock implements SwapResolver {}

void main() {
  late _MockSwapStore store;
  late _MockSwapResolver resolver;
  late SwapWatcher watcher;
  late StreamController<Swap> updates;

  Swap chainSwap(SwapStatus status, {String id = 'swap'}) => Swap.chain(
    id: id,
    keyIndex: 0,
    type: SwapType.liquidToBitcoin,
    status: status,
    network: LiquidNetwork.mainnet,
    creationTime: DateTime(2026, 7),
    sendWalletId: 'w-liquid',
    paymentAddress: 'lq1lockup',
    paymentAmount: 100000,
    sendTxid: 'lockup-txid',
  );

  Future<Result<Swap, SwapsFailure>> resolved(Invocation inv) async =>
      Ok(inv.positionalArguments[0] as Swap);

  setUpAll(() {
    registerFallbackValue(chainSwap(SwapStatus.refundable));
  });

  setUp(() {
    store = _MockSwapStore();
    resolver = _MockSwapResolver();
    updates = StreamController<Swap>.broadcast();
    when(() => resolver.updates).thenAnswer((_) => updates.stream);
    when(() => store.ongoing()).thenAnswer((_) async => const Ok([]));
    when(() => resolver.verifyCompletions())
        .thenAnswer((_) async => const Ok(null));
    when(() => resolver.listen(any())).thenAnswer((_) {});
    when(() => resolver.reconcile(any()))
        .thenAnswer((_) async => const Ok(null));
    when(() => resolver.resolve(any())).thenAnswer(resolved);
    when(() => resolver.resolveScriptPath(any())).thenAnswer(resolved);
    watcher = SwapWatcher(
      store: store,
      resolvers: {SwapProvider.boltz: resolver},
    );
  });

  tearDown(() async {
    await watcher.stop();
    await updates.close();
  });

  test(
    'stop budget includes subscription cancellation and retains ownership',
    () async {
      final cancelled = Completer<void>();
      final release = Completer<void>();
      final heldUpdates = StreamController<Swap>(
        onCancel: () {
          cancelled.complete();
          return release.future;
        },
      );
      when(() => resolver.updates).thenAnswer((_) => heldUpdates.stream);
      watcher.ensureRunning();
      final stopping = watcher.stop();
      await cancelled.future;
      expect(await stopping, isA<Err<void, SwapsFailure>>());
      var drained = false;
      unawaited(watcher.drained.then((_) => drained = true));
      watcher.ensureRunning();
      await watcher.start();
      expect(watcher.isRunning, isFalse);
      expect(drained, isFalse);
      release.complete();
      await watcher.drained;
      expect(drained, isTrue);
      await heldUpdates.close();
    },
  );

  test(
    'start verifies completions, then resolves every ongoing swap',
    () async {
      when(() => store.ongoing()).thenAnswer(
        (_) async => Ok([
          chainSwap(SwapStatus.refundable, id: 'a'),
          chainSwap(SwapStatus.claimable, id: 'b'),
        ]),
      );

      await watcher.start();

      verify(() => resolver.verifyCompletions()).called(1);
      verify(() => resolver.listen(['a', 'b'])).called(1);
      verify(() => resolver.reconcile(['a', 'b'])).called(1);
      verify(() => resolver.resolve(any())).called(2);
    },
  );

  test('an unreadable store drives nothing', () async {
    when(() => store.ongoing())
        .thenAnswer((_) async => const Err(SwapsUnexpectedFailure('db')));

    await watcher.start();

    verifyNever(() => resolver.reconcile(any()));
    verifyNever(() => resolver.resolve(any()));
  });

  test('a failed resolution backs off instead of hot-looping', () async {
    when(() => resolver.resolve(any()))
        .thenAnswer((_) async => const Err(SwapsUnexpectedFailure('electrum')));
    final swap = chainSwap(SwapStatus.refundable);

    await watcher.processSwap(swap);
    await watcher.processSwap(swap);

    verify(() => resolver.resolve(any())).called(1);
  });

  test('a restart while stopped drives nothing', () async {
    await watcher.stop();

    await watcher.restart();

    verifyNever(() => store.ongoing());
  });

  test('a restart clears backoffs so the next sweep acts at once', () async {
    when(() => resolver.resolve(any()))
        .thenAnswer((_) async => const Err(SwapsUnexpectedFailure('electrum')));
    final swap = chainSwap(SwapStatus.refundable);
    when(() => store.ongoing()).thenAnswer((_) async => Ok([swap]));
    await watcher.processSwap(swap);

    await watcher.restart();

    verify(() => resolver.resolve(any())).called(2);
  });

  test('a refund waiting for its timelock is not retried at once', () async {
    when(() => resolver.resolve(any())).thenAnswer(
      (_) async => const Err(SwapsRefundNotFinalFailure('timelock')),
    );
    final swap = chainSwap(SwapStatus.paid);

    await watcher.processSwap(swap);
    await watcher.processSwap(swap);

    verify(() => resolver.resolve(any())).called(1);
  });

  test('a failed swap whose status changed is tried at once', () async {
    when(() => resolver.resolve(any()))
        .thenAnswer((_) async => const Err(SwapsUnexpectedFailure('x')));

    await watcher.processSwap(chainSwap(SwapStatus.pending));
    await watcher.processSwap(chainSwap(SwapStatus.claimable));

    verify(() => resolver.resolve(any())).called(2);
  });

  test('a failed swap gets one retry by itself and then no more, however '
      'often its status is reported again', () async {
    final swap = chainSwap(SwapStatus.claimable);
    when(() => resolver.resolve(any()))
        .thenAnswer((_) async => const Err(SwapsUnexpectedFailure('x')));
    when(() => store.get(any())).thenAnswer((_) async => Ok(swap));
    await watcher.stop();
    watcher = SwapWatcher(
      store: store,
      resolvers: {SwapProvider.boltz: resolver},
      retryDelay: const Duration(milliseconds: 20),
    );
    await watcher.start();

    await watcher.processSwap(swap);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    verify(() => resolver.resolve(any())).called(2);

    for (var replay = 0; replay < 5; replay++) {
      await watcher.processSwap(swap);
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    verifyNever(() => resolver.resolve(any()));
  });

  test('a claim whose lockup is not listed yet is tried again by itself, '
      'without waiting for the heartbeat', () async {
    final swap = chainSwap(SwapStatus.claimable);
    var resolves = 0;
    when(() => resolver.resolve(any())).thenAnswer(
      (_) async => ++resolves == 1
          ? const Err(SwapsLockupNotVisibleFailure())
          : Ok(swap),
    );
    when(() => store.get(any())).thenAnswer((_) async => Ok(swap));
    await watcher.stop();
    watcher = SwapWatcher(
      store: store,
      resolvers: {SwapProvider.boltz: resolver},
      retryDelay: const Duration(seconds: 30),
      lockupRetryDelays: const [Duration(milliseconds: 20)],
    );
    await watcher.start();

    await watcher.processSwap(swap);
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(resolves, 2);
  });

  test('a claim whose lockup stays unlisted is tried at each step of its '
      'ladder and then left to the heartbeat', () async {
    final swap = chainSwap(SwapStatus.claimable);
    when(() => resolver.resolve(any()))
        .thenAnswer((_) async => const Err(SwapsLockupNotVisibleFailure()));
    when(() => store.get(any())).thenAnswer((_) async => Ok(swap));
    await watcher.stop();
    watcher = SwapWatcher(
      store: store,
      resolvers: {SwapProvider.boltz: resolver},
      retryDelay: const Duration(seconds: 30),
      lockupRetryDelays: const [
        Duration(milliseconds: 10),
        Duration(milliseconds: 20),
        Duration(milliseconds: 30),
      ],
    );
    await watcher.start();

    await watcher.processSwap(swap);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    verify(() => resolver.resolve(any())).called(4);

    await watcher.processSwap(swap);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    verifyNever(() => resolver.resolve(any()));
  });

  test(
    'a lockup waiting for a confirmation keeps the single slow retry',
    () async {
      final swap = chainSwap(SwapStatus.claimable);
      when(() => resolver.resolve(any())).thenAnswer(
        (_) async =>
            const Err(SwapsLockupNotVisibleFailure.awaitingConfirmation()),
      );
      when(() => store.get(any())).thenAnswer((_) async => Ok(swap));
      await watcher.stop();
      watcher = SwapWatcher(
        store: store,
        resolvers: {SwapProvider.boltz: resolver},
        retryDelay: const Duration(milliseconds: 120),
        lockupRetryDelays: const [
          Duration(milliseconds: 10),
          Duration(milliseconds: 20),
          Duration(milliseconds: 30),
        ],
      );
      await watcher.start();

      await watcher.processSwap(swap);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      verify(() => resolver.resolve(any())).called(1);

      await Future<void>.delayed(const Duration(milliseconds: 200));
      verify(() => resolver.resolve(any())).called(1);
    },
  );

  test(
    'a lockup that shows up partway up the ladder ends the retries',
    () async {
      final swap = chainSwap(SwapStatus.claimable);
      var resolves = 0;
      when(() => resolver.resolve(any())).thenAnswer(
        (_) async => ++resolves <= 2
            ? const Err(SwapsLockupNotVisibleFailure())
            : Ok(swap),
      );
      when(() => store.get(any())).thenAnswer((_) async => Ok(swap));
      await watcher.stop();
      watcher = SwapWatcher(
        store: store,
        resolvers: {SwapProvider.boltz: resolver},
        lockupRetryDelays: const [
          Duration(milliseconds: 10),
          Duration(milliseconds: 20),
          Duration(milliseconds: 30),
        ],
      );
      await watcher.start();

      await watcher.processSwap(swap);
      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(resolves, 3);
    },
  );

  test('the user can retry a claim the watcher keeps failing', () async {
    when(() => resolver.resolve(any()))
        .thenAnswer((_) async => const Err(SwapsUnexpectedFailure('x')));
    final swap = chainSwap(SwapStatus.claimable);
    when(() => resolver.resolveScriptPath(any()))
        .thenAnswer((_) async => Ok(swap));

    await watcher.processSwap(swap);
    final result = await watcher.retry(swap);

    expect(result, isA<Ok<Swap, SwapsFailure>>());
    verify(() => resolver.resolveScriptPath(any())).called(1);
  });

  test(
    'heartbeat retries resolution even when the Boltz backend is down',
    () async {
      when(() => resolver.reconcile(any()))
          .thenAnswer((_) async => const Err(SwapsUnexpectedFailure('boltz')));
      when(() => store.ongoing())
          .thenAnswer((_) async => Ok([chainSwap(SwapStatus.refundable)]));
      watcher = SwapWatcher(
        store: store,
        resolvers: {SwapProvider.boltz: resolver},
        heartbeat: const Duration(milliseconds: 40),
      );

      await watcher.start();
      await Future<void>.delayed(const Duration(milliseconds: 110));

      expect(
        verify(() => resolver.resolve(any())).callCount,
        greaterThanOrEqualTo(2),
      );
    },
  );

  test('a live update drives the swap', () async {
    await watcher.start();
    updates.add(chainSwap(SwapStatus.refundable));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    verify(() => resolver.resolve(any())).called(1);
  });

  test('stop waits for an action already running', () async {
    final resolution = Completer<Result<Swap, SwapsFailure>>();
    when(() => resolver.resolve(any())).thenAnswer((_) => resolution.future);
    final swap = chainSwap(SwapStatus.claimable);
    unawaited(watcher.processSwap(swap));
    await Future<void>.delayed(Duration.zero);

    var stopped = false;
    final stopping = watcher.stop().then((_) => stopped = true);
    await Future<void>.delayed(Duration.zero);
    expect(stopped, isFalse);

    resolution.complete(Ok(swap));
    await stopping;
    expect(stopped, isTrue);
  });

  test('a stopped watcher acts on nothing until it runs again', () async {
    await watcher.stop();

    await watcher.processSwap(chainSwap(SwapStatus.claimable));
    verifyNever(() => resolver.resolve(any()));

    watcher.ensureRunning();
    await watcher.processSwap(chainSwap(SwapStatus.claimable));
    verify(() => resolver.resolve(any())).called(1);
  });

  group('retry', () {
    test('goes to the script path, not the cooperative resolution', () async {
      final swap = chainSwap(SwapStatus.refundable);

      final result = await watcher.retry(swap);

      expect(result, isA<Ok<Swap, SwapsFailure>>());
      verify(() => resolver.resolveScriptPath(swap)).called(1);
      verifyNever(() => resolver.resolve(any()));
    });

    test(
      'reports busy without queuing beside an action already in flight',
      () async {
        final resolution = Completer<Result<Swap, SwapsFailure>>();
        when(() => resolver.resolve(any()))
            .thenAnswer((_) => resolution.future);
        final swap = chainSwap(SwapStatus.refundable);
        final running = watcher.processSwap(swap);
        await Future<void>.delayed(Duration.zero);

        final result = await watcher.retry(swap);
        expect(
          result,
          isA<Err<Swap, SwapsFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<SwapsBusyFailure>(),
          ),
        );
        verifyNever(() => resolver.resolveScriptPath(any()));

        resolution.complete(Ok(swap));
        await running;
        verifyNever(() => resolver.resolveScriptPath(any()));
        await watcher.retry(swap);
        verify(() => resolver.resolveScriptPath(swap)).called(1);
      },
    );

    test('a successful retry clears the backoff', () async {
      when(
        () => resolver.resolve(any()),
      ).thenAnswer((_) async => const Err(SwapsUnexpectedFailure('electrum')));
      final swap = chainSwap(SwapStatus.refundable);
      await watcher.processSwap(swap);

      await watcher.retry(swap);
      await watcher.processSwap(swap);

      verify(() => resolver.resolve(any())).called(2);
    });
  });

  group('privacy log redaction', () {
    test('automatic watcher paths redact swap ids and raw failure details from LogRecord and persisted log file', () async {
      final previousLogger = log;
      final previousSwapsLog = swapsLog;
      final tempDir = Directory.systemTemp.createTempSync(
        'swaps_watcher_privacy_',
      );
      final realLogger = Logger.replace(directory: tempDir);
      log = realLogger;
      swapsLog = const BullSwapsLog();

      final records =
          <(String message, Object? error, StackTrace? stackTrace)>[];
      final sub = realLogger.logger.logger.onRecord.listen(
        (record) =>
            records.add((record.message, record.error, record.stackTrace)),
      );

      addTearDown(() async {
        await sub.cancel();
        await realLogger.flush();
        swapsLog = previousSwapsLog;
        log = previousLogger;
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      const canarySwapId = 'canary-watcher-swap-id-8001';
      const canaryTimelockSwapId = 'canary-watcher-timelock-id-8002';
      const canaryVerificationErr = 'canary-watcher-verification-error';
      const canaryReconcileErr = 'canary-watcher-reconcile-error';
      const canaryActionErr = 'canary-watcher-action-error';
      const canaryOngoingErr = 'canary-watcher-ongoing-error';

      final swap = chainSwap(SwapStatus.refundable, id: canarySwapId);
      final timelockSwap = chainSwap(
        SwapStatus.refundable,
        id: canaryTimelockSwapId,
      );

      // 1. Sweep with ongoing swaps + reconcile failure + action failure.
      when(() => resolver.verifyCompletions()).thenAnswer(
        (_) async => const Err(SwapsUnexpectedFailure(canaryVerificationErr)),
      );
      when(() => store.ongoing())
          .thenAnswer((_) async => Ok([swap, timelockSwap]));
      when(() => resolver.reconcile(any())).thenAnswer(
        (_) async => const Err(SwapsUnexpectedFailure(canaryReconcileErr)),
      );
      when(() => resolver.resolve(swap)).thenAnswer(
        (_) async => const Err(SwapsUnexpectedFailure(canaryActionErr)),
      );
      when(() => resolver.resolve(timelockSwap))
          .thenAnswer((_) async => const Err(SwapsRefundNotFinalFailure()));

      await watcher.start();

      // 2. Coalesced in-flight processSwap on a fresh swap.
      const canaryInFlightId = 'canary-watcher-inflight-id-8003';
      final inFlightSwap = chainSwap(
        SwapStatus.claimable,
        id: canaryInFlightId,
      );
      final gate = Completer<Result<Swap, SwapsFailure>>();
      when(() => resolver.resolve(inFlightSwap)).thenAnswer((_) => gate.future);
      final first = watcher.processSwap(inFlightSwap);
      await watcher.processSwap(inFlightSwap);
      gate.complete(Ok(inFlightSwap));
      await first;

      // 3. Unreadable ongoing swaps during sweep.
      when(() => store.ongoing()).thenAnswer(
        (_) async => const Err(SwapsUnexpectedFailure(canaryOngoingErr)),
      );
      await watcher.stop();
      final watcher2 = SwapWatcher(
        store: store,
        resolvers: {SwapProvider.boltz: resolver},
      );
      addTearDown(watcher2.stop);
      await watcher2.start();
      await swapsLog.flush();

      verify(() => resolver.resolve(swap)).called(1);
      verify(() => resolver.resolve(timelockSwap)).called(1);
      verify(() => resolver.resolve(inFlightSwap)).called(1);

      final persisted = realLogger.logsFile.readAsStringSync();
      final allText = [
        for (final r in records) '${r.$1}\n${r.$2}\n${r.$3}',
        persisted,
      ].join('\n');
      expect(allText, isNot(contains(canarySwapId)));
      expect(allText, isNot(contains(canaryTimelockSwapId)));
      expect(allText, isNot(contains(canaryInFlightId)));
      expect(allText, isNot(contains(canaryVerificationErr)));
      expect(allText, isNot(contains(canaryReconcileErr)));
      expect(allText, isNot(contains(canaryActionErr)));
      expect(allText, isNot(contains(canaryOngoingErr)));
      expect(persisted, contains('SWAPS: driving 2 ongoing swap(s)'));

      final recordMessages = records.map((r) => r.$1).join('\n');
      expect(recordMessages, contains('SWAPS: driving 2 ongoing swap(s)'));
      expect(
        recordMessages,
        contains(
          'SWAPS: completions not verified op=watcher_verify category=unexpected',
        ),
      );
      expect(
        recordMessages,
        contains(
          'SWAPS: reconcile failed, driving stored op=watcher_reconcile category=unexpected',
        ),
      );
      expect(recordMessages, contains('SWAPS: refund waits for its timelock'));
      expect(persisted, contains('op=watcher_action category=timelock'));
      expect(
        recordMessages,
        contains(
          'SWAPS: action failed status=refundable op=watcher_action category=unexpected',
        ),
      );
      expect(
        recordMessages,
        contains('SWAPS: action already in flight — coalesced'),
      );
      expect(
        recordMessages,
        contains(
          'SWAPS: ongoing swaps unreadable op=watcher_ongoing category=unexpected',
        ),
      );
    });
  });
}
