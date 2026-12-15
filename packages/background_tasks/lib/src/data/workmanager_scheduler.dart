import 'dart:async';
import 'dart:io';

import 'package:bull_logger/bull_logger.dart' show log;
import 'package:meta/meta.dart';
import 'package:workmanager/workmanager.dart';

import '../background_rollout.dart';
import '../domain/background_task.dart';
import '../domain/ports/background_task_scheduler_port.dart';
import '../domain/repositories/background_sync_interval_repository.dart';
import 'shared_preferences_background_sync_interval_repository.dart';

final class WorkmanagerScheduler implements BackgroundTaskSchedulerPort {
  final Workmanager _workmanager;

  WorkmanagerScheduler() : _workmanager = Workmanager();

  @override
  Future<void> initialize(BackgroundTaskDispatcher dispatcher) =>
      _workmanager.initialize(dispatcher);

  @override
  Future<void> cancelByUniqueName(String uniqueName) =>
      _workmanager.cancelByUniqueName(uniqueName);

  @override
  Future<bool> isScheduledByUniqueName(String uniqueName) =>
      // WorkmanagerApple 0.9.11 rejects this in Dart even though its host implements it.
      WorkmanagerHostApi().isScheduledByUniqueName(uniqueName);

  @override
  Future<void> registerPeriodic({
    required String uniqueName,
    required String taskName,
    required Duration frequency,
    required bool requiresNetwork,
    Duration? initialDelay,
  }) => _workmanager.registerPeriodicTask(
    uniqueName,
    taskName,
    frequency: frequency,
    initialDelay: initialDelay,
    constraints: requiresNetwork
        ? Constraints(networkType: NetworkType.connected)
        : null,
    // UPDATE applies a new interval to work already scheduled on the device;
    // KEEP would leave it on the interval it was first registered with.
    existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
  );
}

// Serialize OS mutations across settings screens and startup. Initialization is
// outside this queue so an obsolete suspended initialization cannot hold Off.
Future<void> _pendingSchedule = Future.value();
int _scheduleGeneration = 0;

/// Applies the app's persisted schedule and rollout policy at startup and
/// after a settings change.
Future<void> configureBackgroundTasks(BackgroundTaskDispatcher dispatcher) =>
    applyBackgroundTaskSchedule(
      dispatcher: dispatcher,
      intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
      enabled: backgroundSyncAvailable,
    );

/// Schedules the periodic background tasks at the interval the user chose,
/// and removes the obsolete ones. Called at startup and whenever the
/// interval changes; UPDATE keeps an unchanged schedule's timing.
///
/// [dispatcher] is the host's headless entry point. Without an injected
/// [scheduler], only Android and iOS schedule: desktop has no WorkManager
/// and never had a schedule to cancel.
Future<void> applyBackgroundTaskSchedule({
  required BackgroundTaskDispatcher dispatcher,
  required BackgroundSyncIntervalRepository intervals,
  bool enabled = false,
  BackgroundTaskSchedulerPort? scheduler,
}) => _applyBackgroundTaskSchedule(
  dispatcher: dispatcher,
  intervals: intervals,
  enabled: enabled,
  scheduler: scheduler,
);

@visibleForTesting
Future<void> applyBackgroundTaskScheduleForTesting({
  required BackgroundTaskDispatcher dispatcher,
  required BackgroundSyncIntervalRepository intervals,
  bool enabled = false,
  BackgroundTaskSchedulerPort? scheduler,
  BackgroundTaskPlatform? targetPlatform,
}) => _applyBackgroundTaskSchedule(
  dispatcher: dispatcher,
  intervals: intervals,
  enabled: enabled,
  scheduler: scheduler,
  targetPlatform: targetPlatform,
);

Future<void> _applyBackgroundTaskSchedule({
  required BackgroundTaskDispatcher dispatcher,
  required BackgroundSyncIntervalRepository intervals,
  bool enabled = false,
  BackgroundTaskSchedulerPort? scheduler,
  BackgroundTaskPlatform? targetPlatform,
}) async {
  final generation = ++_scheduleGeneration;
  final target = targetPlatform ?? BackgroundTaskPlatform.current;
  final mobile = target != BackgroundTaskPlatform.unsupported;
  if (scheduler == null && !mobile) return;
  final platform = scheduler ?? WorkmanagerScheduler();
  await platform.initialize(dispatcher);
  await _serializeSchedule(() async {
    if (generation != _scheduleGeneration) return;
    if (target == BackgroundTaskPlatform.ios) {
      await reconcileIosRefreshSchedule(platform, enabled: enabled);
      return;
    }
    final interval = await intervals.read();
    await _cancelObsoleteTasks(platform);
    if (!enabled) {
      await platform.cancelByUniqueName(BackgroundTask.walletsSync.id);
      await platform.cancelByUniqueName(BackgroundTask.swapsClaim.id);
      await platform.cancelByUniqueName(BackgroundTask.logsPrune.id);
      log.config('Background scheduling disabled by rollout gate');
      return;
    }
    final frequency = interval.frequency;
    for (final task in [
      BackgroundTask.walletsSync,
      BackgroundTask.swapsClaim,
    ]) {
      if (frequency == null) {
        await platform.cancelByUniqueName(task.id);
      } else {
        await platform.registerPeriodic(
          uniqueName: task.id,
          taskName: task.name,
          requiresNetwork: true,
          frequency: frequency,
        );
      }
    }
    if (mobile) {
      await platform.registerPeriodic(
        uniqueName: BackgroundTask.logsPrune.id,
        taskName: BackgroundTask.logsPrune.name,
        requiresNetwork: false,
        frequency: const Duration(days: 1),
      );
    }
    log.config('Background sync interval applied=${interval.name}');
  });
}

Future<void> reconcileIosRefreshSchedule(
  BackgroundTaskSchedulerPort scheduler, {
  required bool enabled,
  BackgroundTask? legacyDelivery,
}) async {
  for (final task in {
    ?legacyDelivery,
    BackgroundTask.walletsSync,
    BackgroundTask.logsPrune,
    BackgroundTask.swapsClaim,
  }) {
    await scheduler.cancelByUniqueName(task.id);
  }
  await _cancelObsoleteTasks(scheduler);
  const refresh = BackgroundTask.backgroundRefresh;
  if (!enabled) {
    await scheduler.cancelByUniqueName(refresh.id);
    log.config('Background scheduling disabled by rollout gate');
    return;
  }
  if (await scheduler.isScheduledByUniqueName(refresh.id)) return;
  const delay = Duration(minutes: 15);
  await scheduler.registerPeriodic(
    uniqueName: refresh.id,
    taskName: refresh.name,
    frequency: delay,
    requiresNetwork: false,
    initialDelay: delay,
  );
  log.config('iOS background refresh requested');
}

Future<void> _cancelObsoleteTasks(BackgroundTaskSchedulerPort scheduler) async {
  for (final task in [
    BackgroundTask.swapsSync,
    BackgroundTask.bitcoinSync,
    BackgroundTask.liquidSync,
  ]) {
    await scheduler.cancelByUniqueName(task.id);
  }
}

Future<void> _serializeSchedule(Future<void> Function() action) async {
  final previous = _pendingSchedule;
  final finished = Completer<void>();
  _pendingSchedule = finished.future;
  try {
    await previous;
    await action();
  } finally {
    finished.complete();
  }
}

int _arkScheduleGeneration = 0;

/// Android Ark safety maintenance has its own admission decision, independent
/// of the ordinary sync interval and rollout gate. A funded-off account still
/// requires renewal. Only an authoritative empty/disabled inventory permits
/// renewalRequired:false. No secrets enter WorkManager inputs.
Future<void> applyArkRenewalSchedule({
  required BackgroundTaskDispatcher dispatcher,
  required bool renewalRequired,
  BackgroundTaskSchedulerPort? scheduler,
}) async {
  final generation = ++_arkScheduleGeneration;
  if (scheduler == null && !Platform.isAndroid) return;
  final platform = scheduler ?? WorkmanagerScheduler();
  await platform.initialize(dispatcher);
  await _serializeSchedule(() async {
    if (generation != _arkScheduleGeneration) return;
    if (!renewalRequired) {
      await platform.cancelByUniqueName(BackgroundTask.arkRenewal.id);
      return;
    }
    await platform.registerPeriodic(
      uniqueName: BackgroundTask.arkRenewal.id,
      taskName: BackgroundTask.arkRenewal.name,
      frequency: const Duration(hours: 1),
      requiresNetwork: true,
    );
  });
}
