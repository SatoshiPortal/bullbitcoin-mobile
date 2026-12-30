import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bwk.dart';
import 'package:silent/src/data/bwk_sp_account_repository.dart';
import 'package:silent/src/data/datasources/sp_account_files_datasource.dart';
import 'package:silent/src/domain/entities/sp_backend_config.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/sp_scan_policy.dart';
import 'package:silent/src/domain/usecases/get_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/set_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/usecases/stop_sp_scan_usecase.dart';
import 'package:silent/src/domain/usecases/sync_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/watch_sp_notification_log_usecase.dart';
import 'package:silent/src/domain/usecases/watch_sp_updates_usecase.dart';
import 'package:silent/src/watchers/sp_tip_watcher.dart';

import 'sp_fake_bwk.dart';
import 'sp_fakes.dart';

// The switch, the sync tick and the live repository together, wired as the
// feature graph wires them. Only bwk is faked. The pieces are covered one by
// one elsewhere; what is checked here is what happens between them: who wins
// when a tick and the user act at the same moment, and what the month rule
// does with the numbers bwk reports.

class _MockGetSpWalletUsecase extends Mock implements GetSpWalletUsecase {}

/// The feature gate, which a test can hold closed to stop a start halfway.
class _HeldGate extends FakeSpFeatureGateUsecase {
  Completer<void>? hold;

  @override
  Future<bool> execute({
    BitcoinNetwork? network,
    SpBackendConfig? config,
    bool allowUnconfigured = false,
  }) async {
    await hold?.future;
    return allowed;
  }
}

void main() {
  const tip = 900000;

  late FakeBwk bwk;
  late _HeldGate gate;
  late FakeSpAutoScanRepository switchRepo;
  late BwkSpAccountRepository repo;
  late SetSpAutoScanUsecase setScanning;
  late SyncSpWalletUsecase sync;
  late bool isForeground;
  late StreamSubscription<Object?> listening;
  // Holds the month rule's turn-off halfway, when set.
  Completer<void>? holdTurnOff;

  /// Send what bwk reports and let it reach the repository.
  Future<void> report(SpNotification notification) async {
    bwk.events.add(notification);
    await pumpEventQueue();
  }

  SpScanActivity activity() => repo.scanStatusNow.activity;

  // Everything is built in one go so that a test running on a fake clock can
  // build it again inside that clock's zone.
  void wire() {
    bwk = FakeBwk()..cursor = tip - 10;
    gate = _HeldGate();
    switchRepo = FakeSpAutoScanRepository();
    isForeground = true;
    holdTurnOff = null;
    repo = BwkSpAccountRepository(
      ffi: bwk,
      files: SpAccountFilesDatasource(),
      isScannerWanted: () => isForeground && switchRepo.isEnabledNow,
      isForeground: () => isForeground,
      turnScanningOff: () async {
        await switchRepo.save(isEnabled: false);
        await holdTurnOff?.future;
      },
    );
    final scan = ScanSpWalletUsecase(
      getSpFeatureGateUsecase: gate,
      repository: repo,
    );
    setScanning = SetSpAutoScanUsecase(
      repository: switchRepo,
      scanSpWalletUsecase: scan,
      stopSpScanUsecase: StopSpScanUsecase(repository: repo),
    );
    final getWallet = _MockGetSpWalletUsecase();
    when(() => getWallet.execute())
        .thenAnswer((_) async => Ok(spWallet(lastScannedHeight: bwk.cursor)));
    sync = SyncSpWalletUsecase(
      repository: repo,
      getSpWalletUsecase: getWallet,
      scanSpWalletUsecase: scan,
      getSpAutoScanUsecase: GetSpAutoScanUsecase(repository: switchRepo),
      isForeground: () => isForeground,
    );
    // Starts the notification plumbing, as an open session does.
    listening = repo.notifications.listen((_) {});
  }

  setUp(wire);

  tearDown(() async {
    await listening.cancel();
    await bwk.events.close();
  });

  group('a start asked for as the app leaves the front', () {
    Future<void> turnOnWhileLeaving({int? startHeight}) async {
      await switchRepo.save(isEnabled: false);
      // The start is held at the feature gate while the app leaves.
      gate.hold = Completer<void>();
      final starting = setScanning.execute(
        isEnabled: true,
        startHeight: startHeight,
      );
      await pumpEventQueue();
      isForeground = false;
      await sync.stopFollowing();
      gate.hold!.complete();
      expect(await starting, isA<Ok<void, SilentFailure>>());
    }

    test('does not start a scanner in the background', () async {
      await turnOnWhileLeaving();

      expect(bwk.scanStarts, isEmpty);
      expect(repo.isScannerRunning, isFalse);
      // The user's choice stands: scanning is on.
      expect(switchRepo.isEnabledNow, isTrue);
    });

    test('starts on return, from the height the user chose', () async {
      bwk.cursor = null;
      await turnOnWhileLeaving(startHeight: tip - 50000);
      expect(bwk.scanStarts, isEmpty);

      isForeground = true;
      expect(await sync.execute(), isA<Ok<void, SilentFailure>>());

      // Far more than a month of blocks, and not judged: the user asked.
      expect(bwk.scanStarts, [tip - 50000]);
      await report(
        const SpNotification.scanStarted(from: tip - 50000, to: tip),
      );
      expect(switchRepo.isEnabledNow, isTrue);
      expect(bwk.stopCalls, 0);
    });

    test('a scanner that catches up in the background stops', () async {
      await sync.execute();
      await report(const SpNotification.scanStarted(from: tip - 9, to: tip));
      // The app leaves mid-pass: the pass is left to finish.
      isForeground = false;
      await sync.stopFollowing();
      expect(bwk.stopCalls, 0);

      await report(const SpNotification.scanCompleted());

      expect(bwk.stopCalls, 1);
    });
  });

  group('the month rule', () {
    test(
      'a month of blocks, counted with both ends, is scanned unasked',
      () async {
        bwk.cursor = tip - spAutoScanMaxBlocksBehind;
        await sync.execute();
        await report(
          SpNotification.scanStarted(from: bwk.cursor! + 1, to: tip),
        );

        expect(switchRepo.isEnabledNow, isTrue);
        expect(bwk.stopCalls, 0);
      },
    );

    test('one block more is not', () async {
      bwk.cursor = tip - spAutoScanMaxBlocksBehind - 1;
      await sync.execute();
      await report(SpNotification.scanStarted(from: bwk.cursor! + 1, to: tip));

      expect(switchRepo.isEnabledNow, isFalse);
      expect(bwk.stopCalls, 1);
    });

    test('the scanner is stopped before the opt-out is stored', () async {
      bwk.cursor = tip - 2 * spAutoScanMaxBlocksBehind;
      holdTurnOff = Completer<void>();
      await sync.execute();
      await report(SpNotification.scanStarted(from: bwk.cursor! + 1, to: tip));

      // The write is still pending: scanning already reads off, and bwk
      // already has the stop.
      expect(switchRepo.isEnabledNow, isFalse);
      expect(bwk.stopCalls, 1);
      holdTurnOff!.complete();
      await pumpEventQueue();
    });

    test('a wallet a few blocks behind is scanned unasked', () async {
      await sync.execute();
      await report(SpNotification.scanStarted(from: tip - 9, to: tip));

      expect(bwk.scanStarts, [null]);
      expect(switchRepo.isEnabledNow, isTrue);
      expect(activity(), SpScanActivity.scanning);
    });

    // No header tip takes part: the app cannot tell how far behind the wallet
    // is until bwk has asked the server, so it starts the scanner and judges
    // the first pass it reports.
    test('a wallet two months behind turns scanning off instead', () async {
      bwk.cursor = tip - 2 * spAutoScanMaxBlocksBehind;

      await sync.execute();
      expect(bwk.scanStarts, [null]);
      await report(SpNotification.scanStarted(from: bwk.cursor! + 1, to: tip));

      expect(switchRepo.isEnabledNow, isFalse);
      expect(switchRepo.stored, isFalse);
      expect(bwk.stopCalls, 1);

      await report(const SpNotification.scanStopped());
      expect(activity(), SpScanActivity.idle);
      // Off is off: the next tick starts nothing.
      await sync.execute();
      expect(bwk.scanStarts, [null]);
    });

    test('the user turning it back on scans the same wallet', () async {
      bwk.cursor = tip - 2 * spAutoScanMaxBlocksBehind;
      await sync.execute();
      await report(SpNotification.scanStarted(from: bwk.cursor! + 1, to: tip));
      await report(const SpNotification.scanStopped());

      expect(
        await setScanning.execute(isEnabled: true),
        isA<Ok<void, SilentFailure>>(),
      );
      await report(SpNotification.scanStarted(from: bwk.cursor! + 1, to: tip));

      expect(switchRepo.isEnabledNow, isTrue);
      expect(bwk.stopCalls, 1, reason: 'not stopped a second time');
      expect(activity(), SpScanActivity.scanning);
    });

    // A catch-up the user started is theirs until it reaches the tip: the
    // retries in between are the app's, and they are not judged.
    test(
      'a catch-up the user started survives a failure and a retry',
      () async {
        bwk.cursor = tip - 2 * spAutoScanMaxBlocksBehind;
        await switchRepo.save(isEnabled: false);
        await setScanning.execute(isEnabled: true);
        await report(
          SpNotification.scanStarted(from: bwk.cursor! + 1, to: tip),
        );
        await report(
          const SpNotification.scanFailed(
            message: 'HTTP GET failed: timeout',
            noValidatedHeader: false,
          ),
        );
        expect(activity(), SpScanActivity.retrying);

        await sync.execute();
        await report(
          SpNotification.scanStarted(from: bwk.cursor! + 500, to: tip),
        );

        expect(bwk.scanStarts, [null, null]);
        expect(switchRepo.isEnabledNow, isTrue);
        expect(bwk.stopCalls, 0);
        expect(activity(), SpScanActivity.scanning);
      },
    );

    // The server is a month behind the chain, the wallet is level with the
    // server: there is nothing to scan, so nothing to turn off.
    test('a wallet level with a server that is far behind stays on', () async {
      await sync.execute();
      await report(SpNotification.scanWaiting(tipHeight: bwk.cursor!));

      expect(switchRepo.isEnabledNow, isTrue);
      expect(bwk.stopCalls, 0);
      expect(activity(), SpScanActivity.watching);
    });

    // Judged again on its restart, against a range that can only have shrunk.
    test('a catch-up the app started survives a failure and a retry', () async {
      bwk.cursor = tip - spAutoScanMaxBlocksBehind;
      await sync.execute();
      await report(SpNotification.scanStarted(from: bwk.cursor! + 1, to: tip));
      bwk.cursor = tip - 1000;
      await report(
        const SpNotification.scanFailed(
          message: 'HTTP GET failed: timeout',
          noValidatedHeader: false,
        ),
      );

      await sync.execute();
      await report(SpNotification.scanStarted(from: tip - 999, to: tip + 2));

      expect(bwk.scanStarts, [null, null]);
      expect(switchRepo.isEnabledNow, isTrue);
      expect(bwk.stopCalls, 0);
    });

    test('a wallet that was never scanned is not started unasked', () async {
      bwk.cursor = null;

      expect(await sync.execute(), isA<Ok<void, SilentFailure>>());

      expect(bwk.scanStarts, isEmpty);
      expect(switchRepo.isEnabledNow, isFalse);
    });
  });

  group('a tick that lands while the user turns scanning on', () {
    setUp(() => switchRepo.save(isEnabled: false));

    // The user picks where a never-scanned wallet starts. Were the switch to
    // read on before that start is on record, this tick would find a wallet
    // it may not scan, and turn scanning back off under the user.
    test('finds scanning still off, and leaves the start alone', () async {
      bwk.cursor = null;
      gate.hold = Completer<void>();

      final turningOn = setScanning.execute(
        isEnabled: true,
        startHeight: 800000,
      );
      await pumpEventQueue();
      expect(await sync.execute(), isA<Ok<void, SilentFailure>>());
      expect(bwk.scanStarts, isEmpty);
      gate.hold!.complete();

      expect(await turningOn, isA<Ok<void, SilentFailure>>());
      expect(bwk.scanStarts, [800000]);
      expect(switchRepo.isEnabledNow, isTrue);
      expect(bwk.stopCalls, 0);
    });

    // Setting up a wallet to scan from now. The switch is on by default and
    // the wallet was never scanned, so the session's first tick is busy
    // turning scanning off when the user's start arrives.
    test('one already turning scanning off does not cost the start', () async {
      await switchRepo.save(isEnabled: true);
      bwk.cursor = null;
      holdTurnOff = Completer<void>();

      final tick = sync.execute();
      await pumpEventQueue();
      expect(switchRepo.isEnabledNow, isFalse);
      final turningOn = setScanning.execute(isEnabled: true, startHeight: tip);
      await pumpEventQueue();
      expect(bwk.scanStarts, isEmpty);
      holdTurnOff!.complete();

      expect(await tick, isA<Ok<void, SilentFailure>>());
      expect(await turningOn, isA<Ok<void, SilentFailure>>());
      expect(bwk.scanStarts, [tip]);
      expect(switchRepo.isEnabledNow, isTrue);
      expect(switchRepo.stored, isTrue);
      expect(bwk.stopCalls, 0);
    });

    test('one that lands just after finds the scanner running', () async {
      bwk.cursor = null;
      await setScanning.execute(isEnabled: true, startHeight: 800000);

      expect(await sync.execute(), isA<Ok<void, SilentFailure>>());

      expect(bwk.scanStarts, [800000]);
      expect(switchRepo.isEnabledNow, isTrue);
      expect(bwk.stopCalls, 0);
    });

    // The first attempt never reached the server, so bwk recorded no cursor.
    // The retry is the app's; the start is still the user's.
    test('a retry of a first scan that never got through resumes it', () async {
      bwk.cursor = null;
      await setScanning.execute(isEnabled: true, startHeight: 800000);
      await report(
        const SpNotification.scanFailed(
          message: 'HTTP GET failed: down',
          noValidatedHeader: false,
        ),
      );

      expect(await sync.execute(), isA<Ok<void, SilentFailure>>());

      expect(bwk.scanStarts, [800000, 800000]);
      expect(switchRepo.isEnabledNow, isTrue);
    });
  });

  group('turning scanning off and on again', () {
    test('restarts the scanner once the old one has ended', () async {
      await sync.execute();
      await report(const SpNotification.scanWaiting(tipHeight: tip));

      await setScanning.execute(isEnabled: false);
      expect(activity(), SpScanActivity.stopping);
      final turningOn = setScanning.execute(isEnabled: true);
      await pumpEventQueue();
      expect(bwk.scanStarts, [null]);
      await report(const SpNotification.scanStopped());

      expect(await turningOn, isA<Ok<void, SilentFailure>>());
      expect(bwk.scanStarts, [null, null]);
      expect(switchRepo.isEnabledNow, isTrue);
    });

    // bwk only sees the stop between two requests, so on a stalled link the
    // old scanner can outlive the wait. Scanning then stays off, and says so,
    // rather than read on with nothing running.
    test('stays off, and says so, when the old one will not end', () {
      // What setUp built belongs to the real clock, and tearDown closes it
      // there. This test builds its own, on the fake one.
      final builtInSetUp = (listening, bwk);
      fakeAsync((async) {
        wire();
        unawaited(sync.execute());
        async.flushMicrotasks();
        bwk.events.add(const SpNotification.scanWaiting(tipHeight: tip));
        async.flushMicrotasks();
        unawaited(setScanning.execute(isEnabled: false));
        async.flushMicrotasks();

        Result<void, SilentFailure>? turnedOn;
        unawaited(
          setScanning.execute(isEnabled: true).then((r) => turnedOn = r),
        );
        async.elapse(const Duration(seconds: 6));

        expect(
          (turnedOn! as Err<void, SilentFailure>).failure,
          isA<SilentScanBusy>(),
        );
        expect(switchRepo.isEnabledNow, isFalse);
        expect(bwk.scanStarts, [null]);

        unawaited(listening.cancel());
        unawaited(bwk.events.close());
        async.flushMicrotasks();
      });
      (listening, bwk) = builtInSetUp;
    });
  });

  // The live repository and bwk's header store, not the fakes of each.
  test('a waiting scanner still learns of new blocks', () async {
    bwk.headerTipValue = tip;
    await sync.execute();
    await report(const SpNotification.scanWaiting(tipHeight: tip));
    expect(repo.isScannerRunning, isTrue);
    expect(repo.chainTip(), tip);

    // The scan server stays at the old tip, so bwk reports nothing more.
    for (var blocks = 1; blocks <= 12; blocks++) {
      bwk.headerTipValue = tip + blocks;
      await sync.execute();
    }

    expect(bwk.scanStarts, [null]);
    expect(repo.chainTip(), tip + 12);
  });

  group('leaving the foreground and coming back', () {
    test('before the scanner has ended starts it again', () async {
      await sync.execute();
      await report(const SpNotification.scanWaiting(tipHeight: tip));
      isForeground = false;
      unawaited(sync.stopFollowing());
      await pumpEventQueue();
      expect(activity(), SpScanActivity.stopping);

      isForeground = true;
      final back = sync.execute();
      await pumpEventQueue();
      await report(const SpNotification.scanStopped());

      expect(await back, isA<Ok<void, SilentFailure>>());
      expect(bwk.scanStarts, [null, null]);
      expect(activity(), SpScanActivity.starting);
    });

    test('mid-pass lets the pass finish, then stops the scanner', () async {
      await sync.execute();
      await report(SpNotification.scanStarted(from: tip - 9, to: tip));

      isForeground = false;
      await sync.stopFollowing();
      expect(bwk.stopCalls, 0);
      await report(const SpNotification.scanCompleted());

      expect(bwk.stopCalls, 1);
      expect(switchRepo.isEnabledNow, isTrue);
    });
  });

  // The watcher runs a sync when a scanner stops, and clearing stops it.
  group('clearing the scan state under the tip watcher', () {
    late SpTipWatcher watcher;
    late StreamController<bool> foreground;

    setUp(() {
      foreground = StreamController<bool>.broadcast();
      watcher = SpTipWatcher(
        watchSpUpdatesUsecase: WatchSpUpdatesUsecase(repository: repo),
        syncSpWalletUsecase: sync,
        watchSpNotificationLogUsecase: WatchSpNotificationLogUsecase(
          repository: repo,
        ),
        foregroundChanges: foreground.stream,
        initiallyForeground: true,
      )..start();
    });

    tearDown(() async {
      await watcher.dispose();
      await foreground.close();
    });

    test('starts nothing again, and ends with scanning off', () async {
      await sync.execute();
      await report(SpNotification.scanWaiting(tipHeight: tip));

      final clearing = repo.clearScanState();
      await pumpEventQueue();
      expect(bwk.stopCalls, 1);
      await report(const SpNotification.scanStopped());
      expect(await clearing, isA<Ok<void, SilentFailure>>());
      await pumpEventQueue();

      // The sync the stop set off was turned away while the clear ran, then
      // found a wallet with nothing scanned: not one to start unasked.
      expect(bwk.scanStarts, [null]);
      expect(bwk.cursor, isNull);
      expect(switchRepo.isEnabledNow, isFalse);
    });

    test('a scanner the user stops is not started again', () async {
      await sync.execute();
      await report(SpNotification.scanWaiting(tipHeight: tip));

      await setScanning.execute(isEnabled: false);
      await report(const SpNotification.scanStopped());
      await pumpEventQueue();

      expect(bwk.scanStarts, [null]);
      expect(switchRepo.isEnabledNow, isFalse);
    });

    test(
      'a scanner the app stopped on leaving starts again on return',
      () async {
        await sync.execute();
        await report(SpNotification.scanWaiting(tipHeight: tip));
        isForeground = false;
        foreground.add(false);
        await pumpEventQueue();
        expect(bwk.stopCalls, 1);

        // Back before the scanner has reported its end.
        isForeground = true;
        foreground.add(true);
        await pumpEventQueue();
        await report(const SpNotification.scanStopped());
        await pumpEventQueue();

        expect(bwk.scanStarts, [null, null]);
        expect(repo.isScannerRunning, isTrue);
      },
    );
  });
}
