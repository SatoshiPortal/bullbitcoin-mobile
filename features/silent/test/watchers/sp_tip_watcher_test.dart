import 'package:primitives/primitives.dart';

import 'dart:async';

import 'package:silent/src/domain/entities/sp_notif_log.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_update.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/watch_sp_notification_log_usecase.dart';
import 'package:silent/src/watchers/sp_tip_watcher.dart';
import 'package:silent/src/domain/usecases/sync_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/watch_sp_updates_usecase.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockWatchSpUpdatesUsecase extends Mock
    implements WatchSpUpdatesUsecase {}

class _MockWatchSpNotificationLogUsecase extends Mock
    implements WatchSpNotificationLogUsecase {}

class _MockSyncSpWalletUsecase extends Mock implements SyncSpWalletUsecase {}

void main() {
  late StreamController<SilentUpdate> updates;
  late StreamController<SpNotifLogLine> notificationLog;
  late StreamController<bool> foreground;
  late _MockWatchSpUpdatesUsecase watchUsecase;
  late _MockWatchSpNotificationLogUsecase notificationUsecase;
  late _MockSyncSpWalletUsecase syncUsecase;
  late SpTipWatcher watcher;
  late bool isForeground;

  setUp(() {
    isForeground = true;
    updates = StreamController<SilentUpdate>.broadcast();
    notificationLog = StreamController<SpNotifLogLine>.broadcast();
    foreground = StreamController<bool>.broadcast();
    watchUsecase = _MockWatchSpUpdatesUsecase();
    notificationUsecase = _MockWatchSpNotificationLogUsecase();
    syncUsecase = _MockSyncSpWalletUsecase();
    when(() => watchUsecase.execute()).thenAnswer((_) => updates.stream);
    when(notificationUsecase.execute).thenReturn((
      log: const <SpNotifLogLine>[],
      updates: notificationLog.stream,
    ));
    when(() => syncUsecase.execute())
        .thenAnswer((_) async => const Ok<void, SilentFailure>(null));
    when(() => syncUsecase.stopFollowing()).thenAnswer((_) async {});
    watcher = SpTipWatcher(
      watchSpUpdatesUsecase: watchUsecase,
      syncSpWalletUsecase: syncUsecase,
      watchSpNotificationLogUsecase: notificationUsecase,
      foregroundChanges: foreground.stream,
      isForeground: () => isForeground,
    );
  });

  tearDown(() async {
    await watcher.dispose();
    await updates.close();
    await notificationLog.close();
    await foreground.close();
  });

  Future<void> emit(SilentUpdate update) async {
    updates.add(update);
    await Future<void>.delayed(Duration.zero);
  }

  // Direct add: the retry tests drive the clock themselves through
  // `fakeAsync`, so the helper must not await anything.
  void pushNotification(SpNotification notification) => notificationLog.add(
    SpNotifLogLine(time: DateTime.now(), notification: notification),
  );

  // `start()` runs inside the test body on purpose: a subscription created in
  // `setUp` lives in the real zone, and the retry timers would then ignore the
  // fake clock the `fakeAsync` cases advance.
  test('a tip landing re-runs the sync', () async {
    watcher.start();
    await emit(const SilentChainTipChanged(900000));

    verify(() => syncUsecase.execute()).called(1);
  });

  test('the same tip repeated syncs only once', () async {
    watcher.start();
    await emit(const SilentChainTipChanged(900000));
    await emit(const SilentChainTipChanged(900000));

    verify(() => syncUsecase.execute()).called(1);
  });

  test('a new block syncs again', () async {
    watcher.start();
    await emit(const SilentChainTipChanged(900000));
    await emit(const SilentChainTipChanged(900001));

    verify(() => syncUsecase.execute()).called(2);
  });

  test('a balance change never syncs', () async {
    watcher.start();
    await emit(SilentBalanceChanged(Sats.fromInt(1000)));

    verifyNever(() => syncUsecase.execute());
  });

  // A backend change or a recreate opens a new session with no scanner, and
  // the new session announces the tip the last one already announced.
  test('a session that opens syncs, even on a tip already seen', () async {
    watcher.start();
    await emit(const SilentChainTipChanged(900000));

    await emit(const SilentSetupChanged());
    await emit(const SilentChainTipChanged(900000));

    verify(() => syncUsecase.execute()).called(3);
  });

  // Ending the app session in the background stops the watcher. The app is in
  // front again before the user unlocks it, which starts the watcher again.
  test('one stopped in the background syncs once started in front', () async {
    watcher.start();
    foreground.add(false);
    await Future<void>.delayed(Duration.zero);
    isForeground = false;
    await watcher.dispose();
    foreground.add(true);
    isForeground = true;
    await Future<void>.delayed(Duration.zero);

    watcher.start();
    await emit(const SilentSetupChanged());

    verify(() => syncUsecase.execute()).called(1);
  });

  test('a session that opens in the background does not sync', () async {
    watcher.start();
    foreground.add(false);
    await Future<void>.delayed(Duration.zero);

    await emit(const SilentSetupChanged());

    verifyNever(() => syncUsecase.execute());
  });

  test('a sync failure is swallowed, the watcher stays alive', () async {
    watcher.start();
    when(() => syncUsecase.execute()).thenAnswer(
      (_) async => const Err<void, SilentFailure>(SilentUnexpected('boom')),
    );

    await emit(const SilentChainTipChanged(900000));
    await emit(const SilentChainTipChanged(900001));

    verify(() => syncUsecase.execute()).called(2);
  });

  test('a tip landing in the background never syncs', () async {
    watcher.start();
    foreground.add(false);
    await Future<void>.delayed(Duration.zero);

    await emit(const SilentChainTipChanged(900000));

    verifyNever(() => syncUsecase.execute());
  });

  test('dispose stops further syncs', () async {
    watcher.start();
    await watcher.dispose();

    updates.add(const SilentChainTipChanged(900000));
    await Future<void>.delayed(Duration.zero);

    verifyNever(() => syncUsecase.execute());
  });

  // The retry tests run under `fakeAsync` rather than `testWidgets`: they need
  // the clock to advance past real timers, and the zone their listeners are
  // created in has to be the one that owns them.
  //
  // The syncs are counted by the stub rather than by `verify`: mocktail
  // consumes a matched call once verified, which would make each later count
  // read as zero.
  late int syncs;

  void countSyncs({SilentFailure? failsWith}) {
    syncs = 0;
    when(() => syncUsecase.execute()).thenAnswer((_) async {
      syncs++;
      if (failsWith == null) return const Ok<void, SilentFailure>(null);
      return Err<void, SilentFailure>(failsWith);
    });
  }

  // bwk's scanner ends on its first failure, so each retry that starts it and
  // fails again is reported as a new failure.
  void expectRetriesAfter(
    FakeAsync async,
    SilentFailure failure,
    List<int> delays,
  ) {
    void fail() => pushNotification(SpScanFailed(failure));
    fail();
    async.flushMicrotasks();
    expect(syncs, 0);
    for (final seconds in delays) {
      final before = syncs;
      async.elapse(
        Duration(seconds: seconds) - const Duration(milliseconds: 1),
      );
      expect(syncs, before, reason: 'no retry before $seconds s');
      async.elapse(const Duration(milliseconds: 1));
      expect(syncs, before + 1, reason: 'retry after $seconds s');
      fail();
      async.flushMicrotasks();
    }
  }

  test('a scanner that lost the server is started again every few seconds', () {
    fakeAsync((async) {
      countSyncs();
      watcher.start();

      expectRetriesAfter(async, const SilentBackendUnreachable('down'), [
        2,
        4,
        8,
        8,
        8,
        8,
        8,
      ]);
    });
  });

  // It may well fail the same way again, so it backs off further. It never
  // gives up: scanning is on, so the scanner has to come back.
  test('any other failure is retried too, backing off to about a minute', () {
    fakeAsync((async) {
      countSyncs();
      watcher.start();

      expectRetriesAfter(async, const SilentUnexpected('bad block'), [
        2,
        4,
        8,
        16,
        32,
        64,
        64,
        64,
      ]);
    });
  });

  // No scanner was started, so no failure of its own asks for the next try.
  test('a retry that could not start the scanner is tried again', () {
    fakeAsync((async) {
      countSyncs(failsWith: const SilentSessionBusy('closing'));
      watcher.start();

      pushNotification(const SpScanFailed(SilentBackendUnreachable('down')));
      async.flushMicrotasks();

      async.elapse(const Duration(seconds: 2));
      expect(syncs, 1);
      async.elapse(const Duration(seconds: 4));
      expect(syncs, 2);
      async.elapse(const Duration(seconds: 8));
      expect(syncs, 3);
    });
  });

  for (final (name, gotThrough) in <(String, SpNotification)>[
    ('completes a pass', const SpScanCompleted()),
    ('has nothing left to scan', const SpScanWaiting(900000)),
  ]) {
    test('a scanner that $name cancels the pending retry', () {
      fakeAsync((async) {
        countSyncs();
        watcher.start();
        pushNotification(const SpScanFailed(SilentUnexpected('boom')));
        async.flushMicrotasks();

        pushNotification(gotThrough);
        async.elapse(const Duration(minutes: 5));

        expect(syncs, 0);
      });
    });
  }

  // The app stopped it on leaving the foreground and is already back, or the
  // user turned scanning off: the sync tells the two apart.
  test('a scanner that was stopped runs one sync, and no retry', () {
    fakeAsync((async) {
      countSyncs();
      watcher.start();
      pushNotification(const SpScanFailed(SilentUnexpected('boom')));
      async.flushMicrotasks();

      pushNotification(const SpScanStopped());
      async.flushMicrotasks();
      expect(syncs, 1);

      async.elapse(const Duration(minutes: 5));
      expect(syncs, 1);
    });
  });

  test('a scanner stopped in the background starts no sync', () {
    fakeAsync((async) {
      countSyncs();
      watcher.start();
      foreground.add(false);
      async.flushMicrotasks();

      pushNotification(const SpScanStopped());
      async.elapse(const Duration(minutes: 5));

      expect(syncs, 0);
    });
  });

  // The old scanner had not ended yet, so the start was refused as busy. No
  // scanner means no failure to ask for the next try.
  test('a sync that fails on return to the foreground is tried again', () {
    fakeAsync((async) {
      countSyncs(failsWith: const SilentScanBusy('still stopping'));
      watcher.start();
      foreground.add(false);
      async.flushMicrotasks();

      foreground.add(true);
      async.flushMicrotasks();
      expect(syncs, 1);

      async.elapse(const Duration(seconds: 2));
      expect(syncs, 2);
      async.elapse(const Duration(seconds: 4));
      expect(syncs, 3);
    });
  });

  // The wallet cannot be read, and waiting does not fix that. Each try opens
  // the session again, so it is not tried for ever.
  test('a sync that keeps failing is given up, until the app returns', () {
    fakeAsync((async) {
      countSyncs(failsWith: const SilentUnexpected('SP account create failed'));
      watcher.start();
      foreground.add(false);
      async.flushMicrotasks();
      foreground.add(true);
      async.flushMicrotasks();
      expect(syncs, 1);

      // Five more, at 2, 4, 8, 16 and 32 s.
      async.elapse(const Duration(seconds: 62));
      expect(syncs, 6);
      async.elapse(const Duration(minutes: 30));
      expect(syncs, 6);

      foreground.add(false);
      async.flushMicrotasks();
      foreground.add(true);
      async.flushMicrotasks();
      expect(syncs, 7);
      async.elapse(const Duration(seconds: 2));
      expect(syncs, 8);
    });
  });

  test('a sync that returns after dispose schedules nothing', () {
    fakeAsync((async) {
      final inFlight = Completer<Result<void, SilentFailure>>();
      var syncs = 0;
      when(() => syncUsecase.execute()).thenAnswer((_) {
        syncs++;
        return inFlight.future;
      });
      watcher.start();
      updates.add(const SilentChainTipChanged(900000));
      async.flushMicrotasks();
      expect(syncs, 1);

      unawaited(watcher.dispose());
      async.flushMicrotasks();
      inFlight.complete(const Err(SilentUnexpected('boom')));
      async.elapse(const Duration(minutes: 5));

      expect(syncs, 1);
    });
  });

  test('a retry that gets through starts the delay over', () {
    fakeAsync((async) {
      countSyncs();
      watcher.start();
      expectRetriesAfter(async, const SilentBackendUnreachable('down'), [2, 4]);
      async.elapse(const Duration(seconds: 8));
      expect(syncs, 3);

      // Back online: the scanner runs, then loses the server again later.
      pushNotification(const SpScanWaiting(900000));
      async.flushMicrotasks();
      syncs = 0;

      expectRetriesAfter(async, const SilentBackendUnreachable('down'), [2]);
    });
  });

  test('the scanner stops in the background and a sync restarts it', () {
    fakeAsync((async) {
      countSyncs();
      watcher.start();

      // Nothing polls: the scanner watches for blocks by itself.
      async.elapse(const Duration(minutes: 3));
      expect(syncs, 0);

      foreground.add(false);
      async.flushMicrotasks();
      verify(() => syncUsecase.stopFollowing()).called(1);
      expect(syncs, 0);

      foreground.add(true);
      async.flushMicrotasks();
      expect(syncs, 1);

      // That sync starts the scanner; nothing else is queued behind it.
      async.elapse(const Duration(minutes: 3));
      expect(syncs, 1);
    });
  });

  test('a scanner that fails in the background waits for the foreground', () {
    fakeAsync((async) {
      countSyncs();
      watcher.start();
      foreground.add(false);
      async.flushMicrotasks();

      pushNotification(const SpScanFailed(SilentUnexpected('boom')));
      async.elapse(const Duration(minutes: 5));
      expect(syncs, 0);

      foreground.add(true);
      async.flushMicrotasks();

      expect(syncs, 1);
    });
  });

  test('leaving the foreground cancels the pending retry', () {
    fakeAsync((async) {
      countSyncs();
      watcher.start();
      pushNotification(const SpScanFailed(SilentBackendUnreachable('down')));
      async.flushMicrotasks();

      foreground.add(false);
      async.elapse(const Duration(minutes: 5));

      expect(syncs, 0);
    });
  });
}
