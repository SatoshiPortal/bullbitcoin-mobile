import 'dart:async';
import 'dart:io';

import 'package:bull_logger/bull_logger.dart';

import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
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
    spendableSat: Sats.fromInt(5000),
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

  SpScanStatus pass({
    int from = 800000,
    int to = 850000,
    int? current,
    SpScanPhase phase = SpScanPhase.receive,
    DateTime? startedAt,
  }) => SpScanStatus(
    activity: SpScanActivity.scanning,
    phase: phase,
    from: from,
    to: to,
    current: current ?? from,
    startedAt: startedAt ?? DateTime(2026, 12, 2, 12),
  );

  SpScanStatus watching(int tip) =>
      SpScanStatus(activity: SpScanActivity.watching, to: tip);

  /// Load a wallet scanned up to [lastScannedHeight] with the header tip at
  /// [chainTip].
  Future<void> loadWith({int? lastScannedHeight, int? chainTip}) async {
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        spWalletData(lastScannedHeight: lastScannedHeight, chainTip: chainTip),
      ),
    );
    await cubit.load();
  }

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
    when(() => stopUsecase.execute())
        .thenAnswer((_) async => const Ok<void, SilentFailure>(null));

    cubit = harness.build();
  });

  tearDown(() async {
    await cubit.close();
    await notifController.close();
  });

  group('scan status', () {
    test('a pass shows as scanning, with its range and start time', () async {
      await cubit.load();
      final startedAt = DateTime(2026, 12, 2, 9);

      harness.scan(pass(current: 810000, startedAt: startedAt));
      await pumpEventQueue();

      expect(cubit.state.isScanning, isTrue);
      expect(cubit.state.scanPhase, SpScanPhase.receive);
      expect(cubit.state.scanFrom, 800000);
      expect(cubit.state.scanCurrent, 810000);
      expect(cubit.state.scanTo, 850000);
      expect(cubit.state.scanStartTime, startedAt);
      expect(cubit.state.scanProgress, closeTo(0.2, 0.001));
    });

    test('a wallet behind the tip shows the scanner as starting', () async {
      await loadWith(lastScannedHeight: 90, chainTip: 100);

      harness.scan(const SpScanStatus(activity: SpScanActivity.starting));
      await pumpEventQueue();

      expect(cubit.state.isScanning, isTrue);
      expect(cubit.state.scanPhase, isNull);
      expect(cubit.state.hasScanProgress, isFalse);
    });

    // The scanner is started on every return to the app. On a synced wallet
    // that must not flash a scan that has nothing to do.
    test('a wallet at the tip stays synced while the scanner starts', () async {
      await loadWith(lastScannedHeight: 100, chainTip: 100);

      harness.scan(const SpScanStatus(activity: SpScanActivity.starting));
      await pumpEventQueue();

      expect(cubit.state.isCaughtUp, isTrue);
      expect(cubit.state.isScanning, isFalse);
    });

    test('a scanner that watches for blocks is not a scan under way', () async {
      await loadWith(lastScannedHeight: 100, chainTip: 100);

      harness.scan(watching(100));
      await pumpEventQueue();

      expect(cubit.state.isScanning, isFalse);
      expect(cubit.state.isCaughtUp, isTrue);
    });

    test('a cubit that opens mid-scan shows the scan under way', () async {
      harness.scan(pass(current: 820000));

      await cubit.load();
      await pumpEventQueue();

      expect(cubit.state.isScanning, isTrue);
      expect(cubit.state.scanCurrent, 820000);
      expect(cubit.state.scanProgress, closeTo(0.4, 0.001));
    });

    test('a completed pass records how long it took', () async {
      await cubit.load();
      harness.scan(
        pass(startedAt: DateTime.now().subtract(const Duration(seconds: 90))),
      );
      await pumpEventQueue();

      harness.scan(watching(850000));
      await pumpEventQueue();

      expect(cubit.state.isScanning, isFalse);
      expect(cubit.state.scanLastDurationSecs, inInclusiveRange(90, 95));

      cubit.dismissScanCaughtUp();
      expect(cubit.state.scanLastDurationSecs, isNull);
    });

    // The scanner picks up each new block within a second or two. That is not
    // a scan to report the length of.
    test('a pass of a second or two is not reported', () async {
      await cubit.load();
      harness.scan(
        pass(startedAt: DateTime.now().subtract(const Duration(seconds: 1))),
      );
      await pumpEventQueue();

      harness.scan(watching(850000));
      await pumpEventQueue();

      expect(cubit.state.scanLastDurationSecs, isNull);
    });

    test('a retry shows as a scan under way, with why it retries', () async {
      await cubit.load();
      const failure = SilentBackendUnreachable('HTTP GET failed: timeout');

      harness.scan(
        const SpScanStatus(
          activity: SpScanActivity.retrying,
          phase: SpScanPhase.receive,
          from: 800000,
          to: 850000,
          current: 812000,
          failure: failure,
        ),
      );
      await pumpEventQueue();

      expect(cubit.state.isScanning, isTrue);
      expect(cubit.state.isRetryingScan, isTrue);
      expect(cubit.state.scan.failure, failure);
      // The progress the failed pass had reached is still shown.
      expect(cubit.state.scanCurrent, 812000);
      // No rate to estimate from while nothing runs.
      expect(cubit.state.scanEtaSecs, isNull);
      // A retry is not an error for the user to act on.
      expect(cubit.state.error, isNull);
    });

    test('a stop that was asked for shows as stopping', () async {
      await cubit.load();

      harness.scan(const SpScanStatus(activity: SpScanActivity.stopping));
      await pumpEventQueue();

      expect(cubit.state.isScanning, isTrue);
      expect(cubit.state.isStoppingScan, isTrue);

      harness.scan(SpScanStatus.idle);
      await pumpEventQueue();

      expect(cubit.state.isScanning, isFalse);
      expect(cubit.state.isStoppingScan, isFalse);
    });

    test('a scanner that runs clears the error of a failed start', () async {
      when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
          .thenAnswer((_) async => const Err(SilentScanBusy('busy')));
      await cubit.load();
      await cubit.setAutoScanEnabled(isEnabled: true);
      expect(cubit.state.error, isA<SilentScanBusy>());

      harness.scan(pass());
      await pumpEventQueue();

      expect(cubit.state.error, isNull);
    });

    // The screen opens onto a scan already under way and its own load fails:
    // the failure is the screen's, and the scan did not just start.
    test(
      'a scan found running on opening does not hide a failed load',
      () async {
        when(
          () => loadUsecase.execute(),
        ).thenAnswer((_) async => const Err(SilentUnexpected('read failed')));
        harness.scan(pass(current: 820000));

        await cubit.load();
        await pumpEventQueue();

        expect(cubit.state.isScanning, isTrue);
        expect(cubit.state.error, isA<SilentUnexpected>());

        // A pass that starts after that is news, and does clear it.
        harness.scan(SpScanStatus.idle);
        harness.scan(pass());
        await pumpEventQueue();
        expect(cubit.state.error, isNull);
      },
    );

    test('a status arriving after close() does not throw or emit', () async {
      await cubit.load();
      final emitted = <Object?>[];
      final sub = cubit.stream.listen(emitted.add);

      await cubit.close();
      harness.scan(pass());
      notifController.add(const SpScanStarted(1, 2));
      await pumpEventQueue();

      await sub.cancel();
      expect(emitted, isEmpty);
    });

    test('scanProgress is 0 before the scanner reports a range', () {
      expect(const SpState().scanProgress, 0.0);
    });
  });

  group('Blindbit lag', () {
    test('a pass ending well below the header tip flags the server', () async {
      await loadWith(lastScannedHeight: 900, chainTip: 1000);

      harness.scan(pass(from: 901, to: 990));
      await pumpEventQueue();

      expect(cubit.state.isBlindbitBehind, isTrue);
      expect(cubit.state.blindbitLag?.blocksBehind, 10);
    });

    test('a scanner that catches up with the tip clears it', () async {
      await loadWith(lastScannedHeight: 900, chainTip: 1000);
      harness.scan(pass(from: 901, to: 990));
      await pumpEventQueue();

      harness.scan(watching(1000));
      await pumpEventQueue();

      expect(cubit.state.isBlindbitBehind, isFalse);
    });

    // After a restart the scanner starts caught up and never runs a pass: what
    // it watches from is all that says where the server is.
    test('a scanner that only watches reports where the server is', () async {
      await loadWith(lastScannedHeight: 980, chainTip: 1000);

      harness.scan(watching(980));
      await pumpEventQueue();

      expect(cubit.state.isBlindbitBehind, isTrue);
      expect(cubit.state.isCaughtUp, isFalse);
    });

    test('a few blocks behind is not flagged', () async {
      await loadWith(lastScannedHeight: 900, chainTip: 1000);

      harness.scan(pass(from: 901, to: 998));
      await pumpEventQueue();

      expect(cubit.state.isBlindbitBehind, isFalse);
    });

    test('nothing is judged without a header tip', () async {
      await loadWith(lastScannedHeight: 900);

      harness.scan(pass(from: 901, to: 990));
      await pumpEventQueue();

      expect(cubit.state.blindbitLag, isNull);
      expect(cubit.state.isBlindbitBehind, isFalse);
    });
  });

  group('turning scanning on and off', () {
    test('loading the wallet does not start the scanner', () async {
      await cubit.load();
      await pumpEventQueue();

      verifyNever(
        () => scanUsecase.execute(startHeight: any(named: 'startHeight')),
      );
    });

    test('an Electrum balance push does not start the scanner', () async {
      await cubit.load();

      notifController.add(
        SpElectrumTx(
          kind: SpCoinSource.segwit,
          txid: 'aabbcc',
          amountSat: Sats.fromInt(1000),
        ),
      );
      await pumpEventQueue();

      verifyNever(
        () => scanUsecase.execute(startHeight: any(named: 'startHeight')),
      );
    });

    test('turning it on starts the scanner, as the user asking', () async {
      await harness.autoScanRepo.save(isEnabled: false);
      await cubit.load();
      expect(cubit.state.isAutoScanEnabled, isFalse);

      await cubit.setAutoScanEnabled(isEnabled: true);

      expect(cubit.state.isAutoScanEnabled, isTrue);
      expect(harness.autoScanRepo.stored, isTrue);
      // No `automatic` admission: the start is the user's, so the month rule
      // does not apply to it.
      verify(() => scanUsecase.execute()).called(1);
      verifyNever(() => stopUsecase.execute());
    });

    test('the first scan starts from the height the user chose', () async {
      await cubit.load();

      await cubit.setAutoScanEnabled(isEnabled: true, startHeight: 800000);

      verify(() => scanUsecase.execute(startHeight: 800000)).called(1);
    });

    test('turning it off stops the scanner', () async {
      await cubit.load();
      expect(cubit.state.isAutoScanEnabled, isTrue);

      await cubit.setAutoScanEnabled(isEnabled: false);

      expect(cubit.state.isAutoScanEnabled, isFalse);
      expect(harness.autoScanRepo.stored, isFalse);
      verify(() => stopUsecase.execute()).called(1);
      verifyNever(
        () => scanUsecase.execute(startHeight: any(named: 'startHeight')),
      );
    });

    test('a start that fails is shown', () async {
      when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
          .thenAnswer((_) async => const Err(SilentSessionBusy('closing')));
      await cubit.load();

      await cubit.setAutoScanEnabled(isEnabled: true);

      expect(cubit.state.error, isA<SilentSessionBusy>());
    });

    test(
      'a stop that fails is shown, and scanning is off all the same',
      () async {
        when(() => stopUsecase.execute())
            .thenAnswer((_) async => const Err(SilentScanBusy('busy')));
        await cubit.load();

        await cubit.setAutoScanEnabled(isEnabled: false);

        expect(cubit.state.error, isA<SilentScanBusy>());
        expect(cubit.state.isAutoScanEnabled, isFalse);
      },
    );

    test('a second tap while the first is in flight does nothing', () async {
      final started = Completer<Result<void, SilentFailure>>();
      when(() => scanUsecase.execute(startHeight: any(named: 'startHeight')))
          .thenAnswer((_) => started.future);
      await cubit.load();

      final first = cubit.setAutoScanEnabled(isEnabled: true);
      final second = cubit.setAutoScanEnabled(isEnabled: true);
      await pumpEventQueue();
      started.complete(const Ok(null));
      await Future.wait([first, second]);

      verify(() => scanUsecase.execute()).called(1);
    });

    // The month rule turns scanning off for a wallet too far behind to catch up
    // unasked: no screen did it, and every screen has to show it.
    test('scanning turned off elsewhere reaches the state', () async {
      await cubit.load();
      expect(cubit.state.isAutoScanEnabled, isTrue);

      await harness.autoScanRepo.save(isEnabled: false);
      await pumpEventQueue();

      expect(cubit.state.isAutoScanEnabled, isFalse);
    });
  });

  group('wallet data', () {
    for (final (name, ended) in <(String, SpNotification)>[
      ('completes', const SpScanCompleted()),
      ('is stopped', const SpScanStopped()),
      ('fails', const SpScanFailed(SilentUnexpected('boom'))),
    ]) {
      test('is reloaded when a pass $name', () async {
        await cubit.load();
        clearInteractions(loadUsecase);

        notifController.add(ended);
        await pumpEventQueue();

        verify(() => loadUsecase.execute()).called(1);
      });
    }

    test('a coin found during a pass is loaded when the pass ends', () async {
      await cubit.load();
      harness.scan(pass(from: 1, to: 10));
      await pumpEventQueue();
      // Ignore the initial load() call; assert only what happens during scan.
      clearInteractions(loadUsecase);

      notifController.add(SpNewOutput('o:0', Sats.fromInt(1)));
      await pumpEventQueue();
      // Still scanning: defer the reload (avoid churn during the pass).
      verifyNever(() => loadUsecase.execute());

      harness.scan(watching(10));
      notifController.add(const SpScanCompleted());
      await pumpEventQueue();
      verify(() => loadUsecase.execute()).called(1);
    });

    test('a coin found while the scanner watches is loaded at once', () async {
      await cubit.load();
      harness.scan(watching(10));
      await pumpEventQueue();
      clearInteractions(loadUsecase);

      notifController.add(SpNewOutput('o:0', Sats.fromInt(1)));
      await pumpEventQueue();

      verify(() => loadUsecase.execute()).called(1);
    });

    test('a tip read from the header store reaches the status', () async {
      await cubit.load();
      expect(cubit.state.chainTip, isNull);

      harness.updates.add(const SilentChainTipChanged(978377));
      await pumpEventQueue();

      expect(cubit.state.chainTip, 978377);
    });
  });

  group('clearing the scan state', () {
    setUp(() {
      when(() => harness.clearScanStateUsecase.execute())
          .thenAnswer((_) async => const Ok<void, SilentFailure>(null));
    });

    // Nothing is left to resume from, and the next scan starts where the user
    // chooses: until they have chosen, nothing may scan.
    test('turns scanning off', () async {
      await loadWith(lastScannedHeight: 100, chainTip: 100);

      final cleared = await cubit.clearScanState();

      expect(cleared, isTrue);
      expect(cubit.state.lastScannedHeight, isNull);
      expect(cubit.state.hasScannedBefore, isFalse);
      expect(cubit.state.isAutoScanEnabled, isFalse);
      verify(() => stopUsecase.execute()).called(1);
    });

    test('is refused while a pass runs', () async {
      await cubit.load();
      harness.scan(pass());
      await pumpEventQueue();

      expect(await cubit.clearScanState(), isFalse);

      verifyNever(() => harness.clearScanStateUsecase.execute());
    });

    test('a failure is shown and scanning stays as it was', () async {
      when(() => harness.clearScanStateUsecase.execute())
          .thenAnswer((_) async => const Err(SilentScanBusy('running')));
      await loadWith(lastScannedHeight: 100, chainTip: 100);

      expect(await cubit.clearScanState(), isFalse);

      expect(cubit.state.error, isA<SilentScanBusy>());
      expect(cubit.state.lastScannedHeight, 100);
      expect(cubit.state.isAutoScanEnabled, isTrue);
      verifyNever(() => stopUsecase.execute());
    });
  });

  test(
    'turning scanning off keeps a failure message out of the persisted logs',
    () async {
      final directory = await Directory.systemTemp.createTemp('sp-stop-log-');
      addTearDown(() async {
        await log.flush();
        log = Logger.replace(directory: Directory.current);
        await directory.delete(recursive: true);
      });
      log = Logger.replace(directory: directory);
      when(() => stopUsecase.execute()).thenAnswer(
        (_) async =>
            const Err(SilentSimulationDrifted('coin abc123:0 not found')),
      );
      await cubit.load();

      await cubit.setAutoScanEnabled(isEnabled: false);

      final lines = await log.readLogs();
      expect(
        lines.where((line) => line.contains('SpCubit.setAutoScanEnabled: ')),
        isNotEmpty,
      );
      for (final line in lines) {
        expect(line, isNot(contains('abc123')));
      }
    },
  );

  test('a load failure keeps its message out of the persisted logs', () async {
    final directory = await Directory.systemTemp.createTemp('sp-load-log-');
    addTearDown(() async {
      await log.flush();
      log = Logger.replace(directory: Directory.current);
      await directory.delete(recursive: true);
    });
    log = Logger.replace(directory: directory);
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async =>
          const Err(SilentUnexpected('failed https://sentinel-load.example')),
    );

    await cubit.load();

    final lines = await log.readLogs();
    expect(lines.where((line) => line.contains('SpCubit.load: ')), isNotEmpty);
    for (final line in lines) {
      expect(line, isNot(contains('sentinel-load')));
    }
  });

  test(
    'self-heals when its notification stream closes: the watcher '
    're-establishes and the cubit reloads (session-recycle regression)',
    () async {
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
    },
  );
}
