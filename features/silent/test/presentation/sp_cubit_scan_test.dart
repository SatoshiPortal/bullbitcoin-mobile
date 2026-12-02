import 'dart:async';

import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/entities/sp_wallet.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_update.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../sp_cubit_harness.dart';

import 'package:silent/src/domain/entities/sp_wallet_data.dart';

void main() {
  late SpCubitHarness harness;
  late MockLoadSpWalletDataUsecase loadUsecase;
  late MockWatchSpNotificationsUsecase watchUsecase;
  late MockScanSpWalletUsecase scanUsecase;
  late MockStopSpScanUsecase stopUsecase;
  late SpCubit cubit;
  late StreamController<SpNotification> notifController;

  final fakeBalance = SilentBalance(
    confirmedSat: Sats.fromInt(5000),
    totalUnifiedSat: Sats.fromInt(5000),
  );

  SpWalletData buildData() => SpWalletData(
    wallet: SilentWallet(
      spAddress: 'sp1qtest',
      balance: fakeBalance,
      isScanning: false,
      lastScannedHeight: null,
    ),
    history: <SpPayment>[],
    coins: const [],
    network: BitcoinNetwork.regtest,
  );

  setUp(() {
    harness = SpCubitHarness();
    loadUsecase = harness.loadUsecase;
    watchUsecase = harness.watchUsecase;
    scanUsecase = harness.scanUsecase;
    stopUsecase = harness.stopUsecase;
    notifController = StreamController<SpNotification>.broadcast();

    when(() => loadUsecase.execute())
        .thenAnswer((_) async => Ok<SpWalletData, SilentFailure>(buildData()));
    when(() => watchUsecase.execute())
        .thenAnswer((_) => notifController.stream);
    when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
        .thenAnswer((_) async => const Ok<void, SilentFailure>(null));

    cubit = harness.build();
  });

  tearDown(() async {
    await cubit.close();
    await notifController.close();
  });

  test('retry after BWK started resumes the native checkpoint', () async {
    await cubit.load();
    await cubit.scan(startHeight: 800000);
    notifController.add(const SpScanStarted(800000, 850000));
    notifController.add(const SpScanFailed(SilentUnexpected('boom')));
    await Future<void>.delayed(Duration.zero);

    await cubit.retryScan();

    verifyInOrder([
      () => scanUsecase.execute(startHeight: 800000),
      () => scanUsecase.execute(),
    ]);
  });

  test('a resumed scan clears the error from the previous attempt', () async {
    await cubit.load();
    notifController.add(const SpScanFailed(SilentUnexpected('boom')));
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.error, isA<SilentUnexpected>());

    notifController.add(const SpScanStarted(810000, 850000));
    notifController.add(const SpScanCompleted());
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state.error, isNull);
  });

  test(
    'ScanStarted notification sets isScanning=true and scan bounds',
    () async {
      await cubit.load();

      notifController.add(const SpScanStarted(800000, 850000));
      await Future.delayed(Duration.zero);

      expect(cubit.state.isScanning, true);
      expect(cubit.state.scanFrom, 800000);
      expect(cubit.state.scanTo, 850000);
      expect(cubit.state.scanCurrent, 800000);
      expect(cubit.state.scanStartTime, isNotNull);
    },
  );

  group('Blindbit lag', () {
    Future<void> loadWithChainTip(int? chainTip) async {
      when(() => loadUsecase.execute()).thenAnswer(
        (_) async =>
            Ok<SpWalletData, SilentFailure>(spWalletData(chainTip: chainTip)),
      );
      await cubit.load();
    }

    test('a scan ending well below the header tip flags the server', () async {
      await loadWithChainTip(970180);

      notifController.add(const SpScanStarted(957218, 968876));
      await Future.delayed(Duration.zero);

      expect(cubit.state.blindbitLag?.blindbitTip, 968876);
      expect(cubit.state.blindbitLag?.chainTip, 970180);
      expect(cubit.state.isBlindbitBehind, isTrue);
    });

    test('a later scan that reaches the tip clears it', () async {
      await loadWithChainTip(970180);
      notifController.add(const SpScanStarted(957218, 968876));
      await Future.delayed(Duration.zero);
      notifController.add(const SpScanCompleted());
      await Future.delayed(Duration.zero);

      notifController.add(const SpScanStarted(968877, 970180));
      await Future.delayed(Duration.zero);

      expect(cubit.state.isBlindbitBehind, isFalse);
    });

    test('a few blocks behind is not flagged', () async {
      await loadWithChainTip(970180);

      notifController.add(const SpScanStarted(957218, 970177));
      await Future.delayed(Duration.zero);

      expect(cubit.state.isBlindbitBehind, isFalse);
    });

    test('nothing is judged without a header tip', () async {
      await loadWithChainTip(null);

      notifController.add(const SpScanStarted(957218, 968876));
      await Future.delayed(Duration.zero);

      expect(cubit.state.blindbitLag, isNull);
      expect(cubit.state.isBlindbitBehind, isFalse);
    });
  });

  test(
    'ScanReceiveProgress updates scanCurrent/scanTo, phase=receive',
    () async {
      await cubit.load();

      notifController.add(const SpScanStarted(800000, 850000));
      await Future.delayed(Duration.zero);

      notifController.add(const SpScanReceiveProgress(810000, 850000));
      await Future.delayed(Duration.zero);

      expect(cubit.state.scanCurrent, 810000);
      expect(cubit.state.scanTo, 850000);
      expect(cubit.state.scanPhase, SpScanPhase.receive);
      expect(cubit.state.isScanning, true);
    },
  );

  test('ScanSpendProgress switches to step 2 and rebases the bar', () async {
    await cubit.load();

    notifController.add(const SpScanStarted(800000, 850000));
    await Future.delayed(Duration.zero);
    notifController.add(const SpScanReceiveProgress(850000, 850000));
    await Future.delayed(Duration.zero);

    // First spend update: phase flips, scanFrom rebases to the spend start so
    // progress restarts near 0 (not negative against the receive baseline).
    notifController.add(const SpScanSpendProgress(800000, 850000));
    await Future.delayed(Duration.zero);

    expect(cubit.state.scanPhase, SpScanPhase.spend);
    expect(cubit.state.scanFrom, 800000);
    expect(cubit.state.scanCurrent, 800000);
    expect(cubit.state.scanTo, 850000);
    // Inclusive: the first block of the rebased range already counts, so a
    // just-entered phase reads just above zero rather than flat 0.
    expect(cubit.state.scanProgress, closeTo(0.0, 0.001));
    expect(cubit.state.scanProgress, greaterThan(0));

    notifController.add(const SpScanSpendProgress(825000, 850000));
    await Future.delayed(Duration.zero);
    expect(cubit.state.scanProgress, closeTo(0.5, 0.001));
  });

  test(
    'ScanCompleted notification sets isScanning=false and reloads data',
    () async {
      await cubit.load();
      clearInteractions(loadUsecase);

      notifController.add(const SpScanStarted(800000, 850000));
      await Future.delayed(Duration.zero);

      notifController.add(const SpScanCompleted());
      await Future.delayed(Duration.zero);

      expect(cubit.state.isScanning, false);
      // Total scan duration is captured for the post-scan view.
      expect(cubit.state.scanLastDurationSecs, isNotNull);
      // The one-shot scan runs on a background thread, so ScanCompleted is the
      // done signal that drives the wallet-data reload.
      verify(() => loadUsecase.execute()).called(1);
    },
  );

  test(
    'ScanStopped notification sets isScanning=false and reloads data',
    () async {
      await cubit.load();
      clearInteractions(loadUsecase);

      notifController.add(const SpScanStarted(800000, 850000));
      await Future.delayed(Duration.zero);

      notifController.add(const SpScanStopped());
      await Future.delayed(Duration.zero);

      expect(cubit.state.isScanning, false);
      // Reload so lastScannedHeight reflects where the scan stopped (the next
      // scan resumes from there).
      verify(() => loadUsecase.execute()).called(1);
    },
  );

  test(
    'ScanFailed notification sets isScanning=false, sets error, reloads data',
    () async {
      await cubit.load();
      clearInteractions(loadUsecase);

      notifController.add(
        const SpScanFailed(SilentUnexpected('network error')),
      );
      await Future.delayed(Duration.zero);

      expect(cubit.state.isScanning, false);
      expect(cubit.state.error, isA<SilentUnexpected>());
      expect(
        (cubit.state.error! as SilentUnexpected).logMessage,
        contains('network error'),
      );
      // A partial scan may have updated the stores; refresh once (like Completed).
      verify(() => loadUsecase.execute()).called(1);
    },
  );

  group('no auto-scan on init', () {
    test('SpCubit.load() does not trigger scan', () async {
      await cubit.load();
      await Future.delayed(Duration.zero);

      verifyNever(
        () => scanUsecase.execute(startHeight: any(named: 'startHeight')),
      );
    });

    test('Electrum balance push does not trigger scan', () async {
      await cubit.load();

      notifController.add(
        SpElectrumTx(
          kind: SpCoinSource.segwit,
          txid: 'aabbcc',
          amountSat: Sats.fromInt(1000),
        ),
      );
      await Future.delayed(Duration.zero);

      verifyNever(
        () => scanUsecase.execute(startHeight: any(named: 'startHeight')),
      );
    });
  });

  test(
    'coin notification during scan defers reload to ScanCompleted',
    () async {
      await cubit.load();
      notifController.add(const SpScanStarted(1, 10));
      await Future.delayed(Duration.zero);

      // Ignore the initial load() call; assert only what happens during scan.
      clearInteractions(loadUsecase);

      notifController.add(SpNewOutput('o:0', Sats.fromInt(1)));
      await Future.delayed(Duration.zero);
      // Still scanning: defer the reload (avoid churn during the background scan).
      verifyNever(() => loadUsecase.execute());

      notifController.add(const SpScanCompleted());
      await Future.delayed(Duration.zero);
      // ScanCompleted reloads exactly once.
      verify(() => loadUsecase.execute()).called(1);
    },
  );

  test(
    'scan() invokes ScanSpWalletUsecase.execute once while a scan is active',
    () async {
      await cubit.load();

      await cubit.scan();
      verify(() => scanUsecase.execute(startHeight: null)).called(1);

      await cubit.scan();
      verifyNever(() => scanUsecase.execute(startHeight: null));
    },
  );

  test('scan() only goes through ScanSpWalletUsecase', () async {
    // scan() must only go through ScanSpWalletUsecase, never directly to FFI.
    await cubit.load();
    await cubit.scan();

    verify(() => scanUsecase.execute(startHeight: null)).called(1);
  });

  test('scan(startHeight) forwards the chosen height to the usecase', () async {
    when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
        .thenAnswer((_) async => const Ok<void, SilentFailure>(null));
    await cubit.load();

    await cubit.scan(startHeight: 800000);

    verify(() => scanUsecase.execute(startHeight: 800000)).called(1);
  });

  test(
    'scan() sets error and leaves isScanning false when execute throws',
    () async {
      when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
          .thenAnswer(
            (_) async => const Err<void, SilentFailure>(
              SilentUnexpected('scan start failed'),
            ),
          );
      await cubit.load();

      await cubit.scan();

      expect(cubit.state.isScanning, false);
      expect(cubit.state.error, isA<SilentUnexpected>());
      expect(
        (cubit.state.error! as SilentUnexpected).logMessage,
        contains('scan start failed'),
      );
    },
  );

  test('stopScan() invokes StopSpScanUsecase.execute', () async {
    when(() => stopUsecase.execute()).thenAnswer((_) async => const Ok(null));
    await cubit.load();
    notifController.add(const SpScanStarted(1, 10));
    await pumpEventQueue();

    await cubit.stopScan();

    verify(() => stopUsecase.execute()).called(1);
  });

  test('a tip read from the header store reaches the status', () async {
    await cubit.load();
    expect(cubit.state.chainTip, isNull);

    harness.updates.add(const SilentChainTipChanged(978377));
    await pumpEventQueue();

    expect(cubit.state.chainTip, 978377);
  });

  group('a scan that lost the server', () {
    Future<void> loseServer() async {
      await cubit.load();
      notifController.add(const SpScanStarted(800000, 850000));
      notifController.add(const SpScanReceiveProgress(810000, 850000));
      notifController.add(const SpScanFailed(SilentBackendUnreachable('io')));
      await pumpEventQueue();
    }

    test('shows as reconnecting, not as an error', () async {
      await loseServer();

      expect(cubit.state.isReconnecting, isTrue);
      expect(cubit.state.isScanning, isTrue);
      expect(cubit.state.error, isNull);
      expect(cubit.state.canStopScan, isTrue);
      // The bar stays where the scan got to.
      expect(cubit.state.scanCurrent, 810000);
    });

    test('stays reconnecting until the server answers', () async {
      await loseServer();

      // The retry is under way, but the server has not answered yet.
      notifController.add(const SpScanStarting());
      await pumpEventQueue();
      expect(cubit.state.isReconnecting, isTrue);
      expect(cubit.state.scanCurrent, 810000);

      notifController.add(const SpScanStarted(810001, 850000));
      await pumpEventQueue();
      expect(cubit.state.isReconnecting, isFalse);
      expect(cubit.state.isScanning, isTrue);
      expect(cubit.state.scanCurrent, 810001);
    });

    test('carries on the same bar and timer once it reconnects', () async {
      await loseServer();
      final startedAt = cubit.state.scanStartTime;
      expect(startedAt, isNotNull);

      notifController.add(
        SpScanStarted(
          810001,
          850500,
          startedAt: startedAt!.add(const Duration(seconds: 30)),
        ),
      );
      await pumpEventQueue();

      // Measured from where the scan began, not from the resume point.
      expect(cubit.state.scanFrom, 800000);
      expect(cubit.state.scanCurrent, 810001);
      expect(cubit.state.scanTo, 850500);
      expect(cubit.state.scanStartTime, startedAt);
    });

    test('a new scan after it was stopped starts its own bar', () async {
      when(() => stopUsecase.execute()).thenAnswer((_) async => const Ok(null));
      await loseServer();
      await cubit.stopScan();
      await pumpEventQueue();

      notifController.add(const SpScanStarted(810001, 850000));
      await pumpEventQueue();

      expect(cubit.state.scanFrom, 810001);
    });

    test('shows the error when automatic scanning is off', () async {
      await cubit.setAutoScanEnabled(isEnabled: false);
      await loseServer();

      expect(cubit.state.isReconnecting, isFalse);
      expect(cubit.state.isScanning, isFalse);
      expect(cubit.state.error, isA<SilentBackendUnreachable>());
    });

    test('turning automatic scanning off leaves it interrupted', () async {
      await loseServer();

      await cubit.setAutoScanEnabled(isEnabled: false);

      expect(cubit.state.isReconnecting, isFalse);
      expect(cubit.state.isScanning, isFalse);
    });

    test('Stop pauses it without waiting for a stop report', () async {
      when(() => stopUsecase.execute()).thenAnswer((_) async => const Ok(null));
      await loseServer();
      // The wallet read that follows the stop cannot be relied on to say so.
      when(() => loadUsecase.execute())
          .thenAnswer((_) async => const Err(SilentUnexpected('read failed')));

      await cubit.stopScan();
      await pumpEventQueue();

      verify(() => stopUsecase.execute()).called(1);
      expect(cubit.state.isReconnecting, isFalse);
      expect(cubit.state.isScanning, isFalse);
      expect(cubit.state.isStoppingScan, isFalse);
      expect(cubit.state.isScanPaused, isTrue);
      expect(cubit.state.hasPendingScan, isTrue);
    });
  });

  test('a scan this screen did not launch shows as starting', () async {
    // An automatic scan, or one launched before this screen opened, that bwk
    // has accepted but not reported yet.
    await cubit.load();
    notifController.add(const SpScanStarting());
    await pumpEventQueue();

    expect(cubit.state.isScanning, isTrue);
    expect(cubit.state.scanPhase, isNull);
    expect(cubit.state.hasScanProgress, isFalse);
    expect(cubit.state.canStopScan, isTrue);

    notifController.add(const SpScanStarted(1, 10));
    await pumpEventQueue();
    expect(cubit.state.scanPhase, SpScanPhase.receive);
    expect(cubit.state.scanFrom, 1);
  });

  test('Stop shows as stopping, then paused once the scan stops', () async {
    final stop = Completer<Result<void, SilentFailure>>();
    when(() => stopUsecase.execute()).thenAnswer((_) => stop.future);
    // The wallet read that follows the stop cannot be relied on to say so.
    await cubit.load();
    when(() => loadUsecase.execute())
        .thenAnswer((_) async => const Err(SilentUnexpected('read failed')));
    notifController.add(const SpScanStarted(1, 10));
    await pumpEventQueue();

    final stopping = cubit.stopScan();
    expect(cubit.state.isStoppingScan, isTrue);
    expect(cubit.state.canStopScan, isFalse);
    stop.complete(const Ok(null));
    await stopping;
    notifController.add(const SpScanStopped());
    await pumpEventQueue();

    expect(cubit.state.isScanning, isFalse);
    expect(cubit.state.isStoppingScan, isFalse);
    expect(cubit.state.isScanPaused, isTrue);
    expect(cubit.state.hasPendingScan, isTrue);
  });

  test('a scan that completes despite Stop is not left paused', () async {
    when(() => stopUsecase.execute()).thenAnswer((_) async => const Ok(null));
    await cubit.load();
    when(() => loadUsecase.execute())
        .thenAnswer((_) async => const Err(SilentUnexpected('read failed')));
    notifController.add(const SpScanStarted(1, 10));
    await pumpEventQueue();

    await cubit.stopScan();
    notifController.add(const SpScanCompleted());
    await pumpEventQueue();

    expect(cubit.state.isScanning, isFalse);
    expect(cubit.state.isStoppingScan, isFalse);
    expect(cubit.state.isScanPaused, isFalse);
    expect(cubit.state.hasPendingScan, isFalse);
  });

  test('Stop tapped while the launch is in flight stops it after', () async {
    final launch = Completer<Result<void, SilentFailure>>();
    when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
        .thenAnswer((_) => launch.future);
    when(() => stopUsecase.execute()).thenAnswer((_) async => const Ok(null));
    await cubit.load();

    final scanning = cubit.scan();
    await cubit.stopScan();
    expect(cubit.state.isStoppingScan, isTrue);
    verifyNever(() => stopUsecase.execute());
    launch.complete(const Ok(null));
    await scanning;

    verify(() => stopUsecase.execute()).called(1);
  });

  test('scanProgress getter returns 0.0 when scan bounds are null', () {
    expect(cubit.state.scanProgress, 0.0);
  });

  test('scanProgress getter returns correct fraction', () async {
    await cubit.load();

    notifController.add(const SpScanStarted(0, 100));
    await Future.delayed(Duration.zero);

    notifController.add(const SpScanReceiveProgress(50, 100));
    await Future.delayed(Duration.zero);

    // Inclusive range [0, 100]: block 50 is the 51st of 101.
    expect(cubit.state.scanProgress, closeTo(51 / 101, 0.001));
  });

  group('async edge cases', () {
    test('two synchronous scan() taps invoke the usecase once (double-tap '
        'guard)', () async {
      // Hold the first scan open so the second tap lands inside the window
      // before ScanStarted would flip state.isScanning.
      final gate = Completer<Result<void, SilentFailure>>();
      when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
          .thenAnswer((_) => gate.future);
      await cubit.load();

      final first = cubit.scan();
      final second = cubit.scan();
      gate.complete(const Ok(null));
      await Future.wait([first, second]);

      verify(() => scanUsecase.execute(startHeight: null)).called(1);
    });

    test('a scanner-already-running error does not clear isScanning', () async {
      // The scan really starts (ScanStarted sets isScanning=true) while the
      // execute future is still pending, then reports busy. The catch must not
      // flip isScanning off and wedge the Stop button.
      when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
          .thenAnswer((_) async {
            notifController.add(const SpScanStarted(1, 10));
            await Future.delayed(Duration.zero);
            return const Err<void, SilentFailure>(
              SilentScanBusy('scanner already running'),
            );
          });
      await cubit.load();

      await cubit.scan();
      await Future.delayed(Duration.zero);

      expect(cubit.state.isScanning, true);
      expect(cubit.state.error, isNotNull);
    });

    test('a non-busy scan error still clears isScanning', () async {
      when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
          .thenAnswer((_) async {
            notifController.add(const SpScanStarted(1, 10));
            await Future.delayed(Duration.zero);
            return const Err<void, SilentFailure>(
              SilentUnexpected('backend unreachable'),
            );
          });
      await cubit.load();

      await cubit.scan();
      await Future.delayed(Duration.zero);

      expect(cubit.state.isScanning, false);
      expect(cubit.state.error, isNotNull);
    });

    test(
      'stopScan() ignores a second tap while the request is in flight',
      () async {
        final stop = Completer<Result<void, SilentFailure>>();
        when(() => stopUsecase.execute()).thenAnswer((_) => stop.future);
        await cubit.load();
        notifController.add(const SpScanStarted(1, 10));
        await pumpEventQueue();

        final first = cubit.stopScan();
        await cubit.stopScan();
        stop.complete(const Ok(null));
        await first;

        verify(() => stopUsecase.execute()).called(1);
        expect(cubit.state.error, isNull);
      },
    );

    test('stopScan() exposes a failure so the user can retry Stop', () async {
      when(() => stopUsecase.execute()).thenAnswer(
        (_) async =>
            const Err<void, SilentFailure>(SilentUnexpected('stop failed')),
      );
      await cubit.load();
      notifController.add(const SpScanStarted(1, 10));
      await pumpEventQueue();

      await cubit.stopScan();

      expect(cubit.state.error, isA<SilentUnexpected>());
    });

    test(
      'stopScan() lets a thrown bug propagate instead of hiding it',
      () async {
        when(() => stopUsecase.execute()).thenThrow(StateError('stop failed'));
        await cubit.load();
        notifController.add(const SpScanStarted(1, 10));
        await pumpEventQueue();

        await expectLater(cubit.stopScan(), throwsStateError);
        expect(cubit.state.error, isNull);
      },
    );

    test(
      'a notification arriving after close() does not throw or emit',
      () async {
        await cubit.load();
        final emitted = <Object?>[];
        final sub = cubit.stream.listen(emitted.add);

        await cubit.close();
        // Late notification on the still-open controller must be ignored.
        notifController.add(const SpScanStarted(1, 2));
        await Future.delayed(Duration.zero);

        await sub.cancel();
        expect(emitted, isEmpty);
      },
    );

    test('self-heals when its notification stream closes: the watcher '
        're-establishes and the cubit reloads (session-recycle regression)', () async {
      // A re-establish finds a live wallet, so the watcher re-subscribes and
      // signals reconnect (which reloads the wallet data).
      when(() => harness.ensureUsecase.execute())
          .thenAnswer((_) async => Ok(buildData().wallet));

      await cubit.load();

      // After the session is recycled, watching yields a fresh (open) stream;
      // mirror the real adapter, which establishes a new broadcast stream for
      // the new session. Left open so re-subscription does not loop.
      final freshController = StreamController<SpNotification>.broadcast();
      addTearDown(freshController.close);
      // Subscribing to the fresh stream is the deterministic re-establish
      // signal, so the wait does not depend on machine load.
      final resubscribed = Completer<void>();
      when(() => watchUsecase.execute()).thenAnswer((_) {
        if (!resubscribed.isCompleted) resubscribed.complete();
        return freshController.stream;
      });

      // Simulate the singleton session being disposed out from under the cubit
      // (e.g. a wallet-side full refresh after a network change): its stream
      // completes.
      await notifController.close();
      await resubscribed.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => fail('the watcher never re-subscribed'),
      );
      await pumpEventQueue();

      // The watcher re-established (watched a fresh stream) and the reconnect
      // reloaded the wallet data once. Pinned exactly, so a self-heal loop
      // firing repeatedly fails here instead of passing.
      verify(() => loadUsecase.execute()).called(2);
      verify(() => watchUsecase.execute()).called(2);
    });
  });
}
