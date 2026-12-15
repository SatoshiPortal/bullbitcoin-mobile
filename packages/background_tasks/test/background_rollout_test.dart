import 'package:background_tasks/src/background_rollout.dart';
import 'package:background_tasks/src/data/shared_preferences_background_sync_interval_repository.dart';
import 'package:background_tasks/src/data/workmanager_scheduler.dart';
import 'package:background_tasks/src/domain/background_sync_interval.dart';
import 'package:background_tasks/src/domain/background_task.dart';
import 'package:background_tasks/src/domain/ports/background_task_scheduler_port.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Scheduler implements BackgroundTaskSchedulerPort {
  bool failInitialization = false;
  bool initialized = false;
  final cancelled = <String>[];
  final registered = <String>[];
  final operations = <String>[];
  final pending = <String>{};
  final delays = <Duration?>[];
  final frequencies = <Duration>[];
  final networkRequirements = <bool>[];
  @override
  Future<void> initialize(BackgroundTaskDispatcher dispatcher) async {
    if (failInitialization) throw StateError('initialize failed');
    initialized = true;
  }

  @override
  Future<void> cancelByUniqueName(String uniqueName) async {
    expect(initialized, isTrue, reason: 'initialize before cancellation');
    cancelled.add(uniqueName);
    operations.add('cancel:$uniqueName');
    pending.remove(uniqueName);
  }

  @override
  Future<bool> isScheduledByUniqueName(String uniqueName) async {
    expect(initialized, isTrue, reason: 'initialize before querying');
    operations.add('query:$uniqueName');
    return pending.contains(uniqueName);
  }

  @override
  Future<void> registerPeriodic({
    required String uniqueName,
    required String taskName,
    required Duration frequency,
    required bool requiresNetwork,
    Duration? initialDelay,
  }) async {
    registered.add(uniqueName);
    operations.add('register:$uniqueName');
    pending.add(uniqueName);
    delays.add(initialDelay);
    frequencies.add(frequency);
    networkRequirements.add(requiresNetwork);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('iOS submits at most one periodic request', () async {
    final scheduler = Scheduler();
    await applyBackgroundTaskScheduleForTesting(
      dispatcher: () {},
      intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
      scheduler: scheduler,
      targetPlatform: BackgroundTaskPlatform.ios,
      enabled: true,
    );
    expect(
      scheduler.registered.length,
      lessThanOrEqualTo(1),
      reason: 'Submitted: ${scheduler.registered}',
    );
  });

  test(
    'iOS keeps a pending refresh and re-submits only when missing',
    () async {
      final scheduler = Scheduler();
      const refresh = BackgroundTask.backgroundRefresh;
      Future<void> reconcile() => applyBackgroundTaskScheduleForTesting(
        dispatcher: () {},
        intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
        scheduler: scheduler,
        targetPlatform: BackgroundTaskPlatform.ios,
        enabled: true,
      );

      await reconcile();
      expect(scheduler.registered, [refresh.id]);
      await reconcile();
      expect(scheduler.registered, [refresh.id]);
      scheduler.pending.remove(refresh.id);
      await reconcile();
      expect(scheduler.registered, [refresh.id, refresh.id]);
    },
  );

  test(
    'iOS cancels standalone job IDs before submitting the new refresh',
    () async {
      final scheduler = Scheduler()..pending.add(BackgroundTask.swapsClaim.id);
      await applyBackgroundTaskScheduleForTesting(
        dispatcher: () {},
        intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
        scheduler: scheduler,
        targetPlatform: BackgroundTaskPlatform.ios,
        enabled: true,
      );
      expect(scheduler.registered, [BackgroundTask.backgroundRefresh.id]);
      expect(
        scheduler.operations,
        containsAllInOrder([
          'cancel:${BackgroundTask.walletsSync.id}',
          'cancel:${BackgroundTask.logsPrune.id}',
          'cancel:${BackgroundTask.swapsClaim.id}',
          'query:${BackgroundTask.backgroundRefresh.id}',
          'register:${BackgroundTask.backgroundRefresh.id}',
        ]),
      );
      expect(scheduler.pending, {BackgroundTask.backgroundRefresh.id});
      expect(scheduler.delays, [const Duration(minutes: 15)]);
    },
  );

  test('iOS keeps the same refresh when the wallet interval is Off', () async {
    const intervals = SharedPreferencesBackgroundSyncIntervalRepository();
    expect(await intervals.write(BackgroundSyncInterval.off), isA<Ok>());
    final scheduler = Scheduler();
    await applyBackgroundTaskScheduleForTesting(
      dispatcher: () {},
      intervals: intervals,
      scheduler: scheduler,
      targetPlatform: BackgroundTaskPlatform.ios,
      enabled: true,
    );
    expect(scheduler.cancelled, contains(BackgroundTask.walletsSync.id));
    expect(scheduler.registered, [BackgroundTask.backgroundRefresh.id]);
    expect(scheduler.delays, [const Duration(minutes: 15)]);
  });

  test('closed iOS rollout cancels the refresh and standalone jobs', () async {
    final scheduler = Scheduler()
      ..pending.add(BackgroundTask.backgroundRefresh.id);
    await applyBackgroundTaskScheduleForTesting(
      dispatcher: () {},
      intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
      scheduler: scheduler,
      targetPlatform: BackgroundTaskPlatform.ios,
    );
    expect(
      scheduler.cancelled,
      containsAll([
        BackgroundTask.walletsSync.id,
        BackgroundTask.logsPrune.id,
        BackgroundTask.swapsClaim.id,
        BackgroundTask.backgroundRefresh.id,
      ]),
    );
    expect(scheduler.registered, isEmpty);
    expect(scheduler.pending, isEmpty);
  });

  test('Android keeps separate wallet, swap and daily log work', () async {
    const intervals = SharedPreferencesBackgroundSyncIntervalRepository();
    expect(await intervals.write(BackgroundSyncInterval.minutes30), isA<Ok>());
    final scheduler = Scheduler();
    await applyBackgroundTaskScheduleForTesting(
      dispatcher: () {},
      intervals: intervals,
      scheduler: scheduler,
      targetPlatform: BackgroundTaskPlatform.android,
      enabled: true,
    );
    expect(scheduler.registered, [
      BackgroundTask.walletsSync.id,
      BackgroundTask.swapsClaim.id,
      BackgroundTask.logsPrune.id,
    ]);
    expect(scheduler.delays, [null, null, null]);
    expect(scheduler.frequencies, [
      const Duration(minutes: 30),
      const Duration(minutes: 30),
      const Duration(days: 1),
    ]);
    expect(scheduler.networkRequirements, [true, true, false]);
  });

  test(
    'Android Off cancels wallets and claims and keeps daily log work',
    () async {
      const intervals = SharedPreferencesBackgroundSyncIntervalRepository();
      expect(await intervals.write(BackgroundSyncInterval.off), isA<Ok>());
      final scheduler = Scheduler();
      await applyBackgroundTaskScheduleForTesting(
        dispatcher: () {},
        intervals: intervals,
        scheduler: scheduler,
        targetPlatform: BackgroundTaskPlatform.android,
        enabled: true,
      );
      expect(
        scheduler.cancelled,
        containsAll([
          BackgroundTask.walletsSync.id,
          BackgroundTask.swapsClaim.id,
        ]),
      );
      expect(scheduler.registered, [BackgroundTask.logsPrune.id]);
      expect(scheduler.delays, [null]);
      expect(scheduler.frequencies, [const Duration(days: 1)]);
    },
  );
  test(
    'disabled schedule cancels persisted work without registering anything',
    () async {
      final scheduler = Scheduler();
      await applyBackgroundTaskSchedule(
        dispatcher: () {},
        intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
        scheduler: scheduler,
      );
      expect(scheduler.registered, isEmpty);
      // Ark renewal keeps its own schedule, so turning ordinary sync off never cancels it.
      expect(
        scheduler.cancelled,
        containsAll(
          BackgroundTask.values
              .where(
                (task) =>
                    task != BackgroundTask.arkRenewal &&
                    task != BackgroundTask.backgroundRefresh,
              )
              .map((task) => task.id),
        ),
      );
      expect(
        scheduler.cancelled,
        isNot(contains(BackgroundTask.arkRenewal.id)),
      );
    },
  );
  test('initialization failure never cancels schedules', () async {
    final scheduler = Scheduler()..failInitialization = true;
    await expectLater(
      applyBackgroundTaskSchedule(
        dispatcher: () {},
        intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
        scheduler: scheduler,
      ),
      throwsStateError,
    );
    expect(scheduler.cancelled, isEmpty);
    expect(scheduler.registered, isEmpty);
  });
  test(
    'explicit maintainer activation registers the selected interval',
    () async {
      final scheduler = Scheduler();
      await applyBackgroundTaskSchedule(
        dispatcher: () {},
        intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
        scheduler: scheduler,
        enabled: true,
      );
      expect(
        scheduler.registered,
        containsAll([
          BackgroundTask.walletsSync.id,
          BackgroundTask.swapsClaim.id,
        ]),
      );
    },
  );
}
