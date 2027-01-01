import 'package:background_tasks/background_tasks.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Scheduler implements BackgroundTaskSchedulerPort {
  bool failInitialization = false;
  bool initialized = false;
  final cancelled = <String>[];
  final registered = <String>[];
  final operations = <(String, String)>[];
  @override
  Future<void> initialize(BackgroundTaskDispatcher dispatcher) async {
    if (failInitialization) throw StateError('initialize failed');
    initialized = true;
  }

  @override
  Future<void> cancelByUniqueName(String uniqueName) async {
    expect(initialized, isTrue, reason: 'initialize before cancellation');
    // Record completion, not invocation: iOS registration must await cancellation.
    await Future<void>.value();
    cancelled.add(uniqueName);
    operations.add(('cancel', uniqueName));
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
    operations.add(('register', uniqueName));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('iOS cancels legacy prune before registering wallet refresh', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final scheduler = Scheduler();
    const intervals = SharedPreferencesBackgroundSyncIntervalRepository();
    expect(await intervals.write(BackgroundSyncInterval.off), isA<Ok>());
    await applyBackgroundTaskSchedule(
      dispatcher: () {},
      intervals: intervals,
      scheduler: scheduler,
      enabled: true,
    );
    expect(
      scheduler.cancelled,
      containsAll([BackgroundTask.walletsSync.id, BackgroundTask.logsPrune.id]),
    );
    expect(scheduler.registered, isEmpty);
    scheduler.operations.clear();

    expect(await intervals.write(BackgroundSyncInterval.minutes15), isA<Ok>());
    await applyBackgroundTaskSchedule(
      dispatcher: () {},
      intervals: intervals,
      scheduler: scheduler,
      enabled: true,
    );

    expect(
      scheduler.operations.where(
        (operation) =>
            operation.$2 == BackgroundTask.logsPrune.id ||
            operation.$2 == BackgroundTask.walletsSync.id,
      ),
      [
        ('cancel', BackgroundTask.logsPrune.id),
        ('register', BackgroundTask.walletsSync.id),
      ],
    );
  });

  test('Android still registers wallet sync and daily log pruning', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final scheduler = Scheduler();
    await applyBackgroundTaskSchedule(
      dispatcher: () {},
      intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
      scheduler: scheduler,
      enabled: true,
    );

    expect(scheduler.registered, [
      BackgroundTask.walletsSync.id,
      BackgroundTask.logsPrune.id,
    ]);
    expect(scheduler.cancelled, isNot(contains(BackgroundTask.logsPrune.id)));
  });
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
              .where((task) => task != BackgroundTask.arkRenewal)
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
      expect(scheduler.registered, contains(BackgroundTask.walletsSync.id));
    },
  );
}
