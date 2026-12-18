import 'dart:async';

import 'package:bull_logger/bull_logger.dart' show log;
import 'package:legacy_storage/coordination.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:workmanager/workmanager.dart';

import '../background_rollout.dart';
import '../domain/background_sync_interval.dart';
import '../domain/background_task.dart';
import '../domain/background_task_execution_result.dart';
import '../domain/background_tasks_failure.dart';
import '../domain/ports/background_task_logger_port.dart';
import '../domain/ports/background_task_scheduler_port.dart';
import '../domain/repositories/background_sync_interval_repository.dart';
import 'shared_preferences_background_sync_interval_repository.dart';
import 'wallet_attempt_repository.dart';
import 'workmanager_scheduler.dart';

/// iOS ends a refresh task after about 30 s, Android a worker after 10 min;
/// the budget leaves room for startup and for delivering notifications.
final backgroundRunBudget = _runBudget(BackgroundTaskPlatform.current);

Duration _runBudget(BackgroundTaskPlatform platform) => switch (platform) {
  BackgroundTaskPlatform.ios => const Duration(seconds: 20),
  _ => const Duration(minutes: 8),
};

final _invocationKey = Object();
final _walletAttemptKey = Object();

typedef BackgroundTaskHandler =
    Future<BackgroundTaskExecutionResult> Function();
typedef BackgroundTaskSetup = Future<BackgroundTaskHandler> Function(
  BackgroundTaskResources resources,
);
typedef BackgroundTaskBootstrap = Future<BackgroundTaskRunner> Function(
  BackgroundTask task,
);
typedef _WalletAttempt =
    Future<Result<bool, BackgroundTasksFailure>> Function();
typedef _TaskRun = ({BackgroundTaskExecutionResult result, bool closed});

/// The shell owns the top-level entry point and supplies a fresh bootstrap for
/// every isolate. No package singleton is shared across WorkManager isolates.
void runWorkmanagerTaskDispatcher(
  Future<BackgroundTaskRunner> Function(
    BackgroundTask task, {
    required Stopwatch clock,
  })
  bootstrap,
) {
  Workmanager().executeTask((taskName, _) {
    final deliveryStartedAt = DateTime.now();
    final clock = Stopwatch()..start();
    return _mapBackgroundTaskResult(
      taskName,
      (task) => bootstrap(task, clock: clock),
      clock: clock,
      deliveryStartedAt: deliveryStartedAt,
    );
  });
}

/// False asks Android to retry and marks the iOS refresh unsuccessful.
Future<bool> mapBackgroundTaskResult(
  String taskName,
  BackgroundTaskBootstrap bootstrap,
) => _mapBackgroundTaskResult(taskName, bootstrap);

@visibleForTesting
Future<bool> mapBackgroundTaskResultForTesting(
  String taskName,
  BackgroundTaskBootstrap bootstrap, {
  BackgroundTaskPlatform? targetPlatform,
  Stopwatch? clock,
  DateTime? deliveryStartedAt,
  BackgroundTaskSchedulerPort? scheduler,
  bool rolloutEnabled = backgroundSyncEnabled,
}) => _mapBackgroundTaskResult(
  taskName,
  bootstrap,
  targetPlatform: targetPlatform,
  clock: clock,
  deliveryStartedAt: deliveryStartedAt,
  scheduler: scheduler,
  rolloutEnabled: rolloutEnabled,
);

Future<bool> _mapBackgroundTaskResult(
  String taskName,
  BackgroundTaskBootstrap bootstrap, {
  BackgroundTaskPlatform? targetPlatform,
  Stopwatch? clock,
  DateTime? deliveryStartedAt,
  BackgroundTaskSchedulerPort? scheduler,
  bool rolloutEnabled = backgroundSyncEnabled,
}) async {
  final startedAt = deliveryStartedAt ?? DateTime.now();
  final task = BackgroundTask.resolve(taskName);
  // Acknowledge unknown and obsolete work without opening wallet resources.
  if (task == null || task == BackgroundTask.swapsSync) return true;
  final platform = targetPlatform ?? BackgroundTaskPlatform.current;
  final isIos = platform == BackgroundTaskPlatform.ios;
  if ((task == BackgroundTask.backgroundRefresh && !isIos) ||
      (task == BackgroundTask.swapsClaim && isIos)) {
    return true;
  }
  final invocation = (
    clock: clock ?? (Stopwatch()..start()),
    budget: _runBudget(platform),
  );
  try {
    final legacyRefresh =
        task == BackgroundTask.walletsSync || task == BackgroundTask.logsPrune;
    final iosRefresh =
        isIos && (legacyRefresh || task == BackgroundTask.backgroundRefresh);
    if (iosRefresh && (legacyRefresh || !rolloutEnabled)) {
      await reconcileIosRefreshSchedule(
        scheduler ?? WorkmanagerScheduler(),
        enabled: rolloutEnabled,
        legacyDelivery: legacyRefresh ? task : null,
      );
      if (!rolloutEnabled) return true;
    }
    return await runZoned(() async {
      if (iosRefresh) {
        return _runIosRefresh(
          bootstrap,
          mayAdmit: () => invocation.clock.elapsed < invocation.budget,
          deliveryStartedAt: startedAt,
        );
      }
      final result = await (await bootstrap(task)).run(task);
      return !result.shouldRetry;
    }, zoneValues: {_invocationKey: invocation});
  } catch (error) {
    await _logStartupFailure(error);
    return false;
  }
}

Future<bool> _runIosRefresh(
  BackgroundTaskBootstrap bootstrap, {
  required bool Function() mayAdmit,
  required DateTime deliveryStartedAt,
}) async {
  if (!mayAdmit()) return true;
  final prune = await _runRefreshJob(
    BackgroundTask.logsPrune,
    bootstrap,
    mayStart: mayAdmit,
  );
  if (!prune.closed) return false;
  var retry = prune.result.shouldRetry;
  if (!mayAdmit()) return !retry;

  const intervals = SharedPreferencesBackgroundSyncIntervalRepository();
  if ((await intervals.read()).frequency == null || !mayAdmit()) {
    return !retry;
  }
  final claims = await _runRefreshJob(
    BackgroundTask.swapsClaim,
    bootstrap,
    mayStart: mayAdmit,
  );
  if (!claims.closed) return false;
  retry = retry || claims.result.shouldRetry;
  if (!mayAdmit()) return !retry;

  const attempts = WalletAttemptRepository();
  final frequency = (await intervals.read()).frequency;
  if (frequency == null) return !retry;
  final DateTime? lastAttempt;
  switch (await attempts.read()) {
    case Ok(:final value):
      lastAttempt = value;
    case Err():
      return false;
  }
  if (!mayAdmit() ||
      !_walletAttemptDue(lastAttempt, deliveryStartedAt, frequency)) {
    return !retry;
  }

  var recordedAttempt = false;
  Future<Result<bool, BackgroundTasksFailure>> admitWalletAttempt() async {
    final Duration? latestFrequency;
    try {
      latestFrequency = (await intervals.read()).frequency;
    } on Exception {
      return const Err(BackgroundSyncIntervalFailure());
    }
    if (latestFrequency == null || !mayAdmit()) return const Ok(false);
    if (!_walletAttemptDue(lastAttempt, deliveryStartedAt, latestFrequency)) {
      return const Ok(false);
    }
    final recorded = await attempts.record(deliveryStartedAt);
    if (recorded case Ok()) recordedAttempt = true;
    return recorded.map((_) => true);
  }

  var walletRetry = true;
  try {
    final wallet = await runZoned(
      () => _runRefreshJob(BackgroundTask.walletsSync, bootstrap),
      zoneValues: {_walletAttemptKey: admitWalletAttempt},
    );
    walletRetry = !wallet.closed || wallet.result.shouldRetry;
    return !retry && !walletRetry;
  } finally {
    if (walletRetry && recordedAttempt) {
      final restored = await attempts.restore(
        lastAttempt,
        replacing: deliveryStartedAt,
      );
      if (restored case Err()) {
        log.warning('Background wallet attempt restore failed');
        await log.flush();
      }
    }
  }
}

bool _walletAttemptDue(
  DateTime? lastAttempt,
  DateTime now,
  Duration frequency,
) {
  if (lastAttempt == null) return true;
  final elapsed = now.difference(lastAttempt);
  return elapsed.isNegative || elapsed >= frequency;
}

Future<_TaskRun> _runRefreshJob(
  BackgroundTask task,
  BackgroundTaskBootstrap bootstrap, {
  bool Function()? mayStart,
}) async {
  try {
    return await (await bootstrap(task))._run(task, mayStart: mayStart);
  } on Exception catch (error) {
    await _logStartupFailure(error);
    return (
      result: const BackgroundTaskExecutionResult.retry(),
      closed: error is! _SetupCleanupFailure,
    );
  }
}

Future<void> _logStartupFailure(Object error) async {
  final cause = error is _SetupCleanupFailure ? error.originalError : error;
  log.warning('Background startup failed type=${cause.runtimeType}');
  await log.flush();
}

/// Resources acquired by one selected headless task, never the app locator.
/// Register cleanup immediately after acquisition, before the next await.
final class BackgroundTaskResources {
  final List<FutureOr<void> Function()> _cleanup = [];
  final _invocation =
      Zone.current[_invocationKey] as ({Stopwatch clock, Duration budget})? ??
      (clock: Stopwatch()..start(), budget: backgroundRunBudget);
  bool _closed = false;
  final LifecycleAdmission? _admission;

  BackgroundTaskResources({this._admission});

  RuntimeAdmission? get storageAdmission => switch (_admission) {
    RuntimeAdmission admission => admission,
    _ => null,
  };

  Duration get remainingBudget {
    final remaining = _invocation.budget - _invocation.clock.elapsed;
    return remaining.isNegative ? Duration.zero : remaining;
  }

  bool get mayAdmitNextStage => !_closed && remainingBudget > Duration.zero;

  @useResult
  Future<Result<bool, BackgroundTasksFailure>> admitWalletAttempt() async {
    final admit = Zone.current[_walletAttemptKey] as _WalletAttempt?;
    if (admit == null) return const Ok(true);
    return mayAdmitNextStage ? admit() : const Ok(false);
  }

  void onClose(FutureOr<void> Function() dispose) {
    if (_closed) throw StateError('Background resources already closed');
    final admission = _admission;
    if (admission == null) {
      _cleanup.add(dispose);
    } else {
      final handle = admission.track(() async {
        await dispose();
      });
      _cleanup.add(handle.close);
    }
  }

  /// Closes in reverse order of acquisition, attempting every close.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    Object? firstFailure;
    StackTrace? firstStack;
    for (final dispose in _cleanup.reversed) {
      try {
        await dispose();
      } catch (error, stack) {
        // Cleanup must continue even for a programming error, then rethrow it.
        firstFailure ??= error;
        firstStack ??= stack;
      }
    }
    _cleanup.clear();
    try {
      await _admission?.close();
    } catch (error, stack) {
      firstFailure ??= error;
      firstStack ??= stack;
    }
    if (firstFailure != null && firstStack != null) {
      Error.throwWithStackTrace(firstFailure, firstStack);
    }
  }
}

final class BackgroundTaskRunner {
  final BackgroundTaskLoggerPort logger;
  final Map<BackgroundTask, BackgroundTaskHandler> handlers;
  final Future<void> Function()? onFinished;

  const BackgroundTaskRunner({
    required this.logger,
    required this.handlers,
    this.onFinished,
  });

  /// Builds only the selected task, before anything else is opened. A setup
  /// opens only its task's capabilities and registers each owned resource
  /// for cleanup; a wallet setup checks the app schema before opening its
  /// database. A partial startup closes what it opened, in reverse order.
  /// If setup and cleanup both fail, throws an exception wrapping the original setup error and stack.
  static Future<BackgroundTaskRunner> forTask({
    required BackgroundTask task,
    required BackgroundTaskLoggerPort logger,
    required BackgroundSyncIntervalRepository intervals,
    required Map<BackgroundTask, BackgroundTaskSetup> tasks,
    RuntimeAdmission? admission,
  }) async {
    final resources = BackgroundTaskResources(admission: admission);
    try {
      final setup = tasks[task];
      final handlers = <BackgroundTask, BackgroundTaskHandler>{};
      final optedOut =
          (task == BackgroundTask.walletsSync ||
              task == BackgroundTask.swapsClaim) &&
          await intervals.read() == BackgroundSyncInterval.off;
      if (optedOut) {
        logger.write(
          BackgroundLogLevel.fine,
          'Background admission stopped: category=opt_out',
        );
      }
      if (setup != null && task != BackgroundTask.swapsSync && !optedOut) {
        handlers[task] = await setup(resources);
      }
      return BackgroundTaskRunner(
        logger: logger,
        handlers: handlers,
        onFinished: resources.close,
      );
    } catch (error, stack) {
      try {
        await resources.close();
      } catch (_) {
        final failure = _SetupCleanupFailure(error, stack);
        Error.throwWithStackTrace(failure, failure.originalStack);
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<BackgroundTaskExecutionResult> run(BackgroundTask task) async =>
      (await _run(task)).result;

  Future<_TaskRun> _run(
    BackgroundTask task, {
    bool Function()? mayStart,
  }) async {
    late BackgroundTaskExecutionResult result;
    final stopwatch = Stopwatch()..start();
    try {
      _fine('Background task ${task.name} started');
      final handler = handlers[task];
      result = handler == null || mayStart?.call() == false
          ? const BackgroundTaskExecutionResult.success()
          : await handler();
      if (result.status == BackgroundTaskExecutionStatus.permanentFailure) {
        _warning('Background task permanently failed');
      }
    } catch (error) {
      _warning('Background task failed unexpectedly type=${error.runtimeType}');
      result = const BackgroundTaskExecutionResult.retry();
    }
    _fine(
      'Background task ${task.name} finished status=${result.status.name} '
      'elapsed_ms=${stopwatch.elapsedMilliseconds}',
    );

    // Logging failure does not change completed work. Resource cleanup failure
    // requires retry: a quarantined admission may still own live handles.
    try {
      await logger.flush();
    } catch (error) {
      _warning('Background task log flush failed type=${error.runtimeType}');
    }
    try {
      await onFinished?.call();
    } catch (error) {
      _warning('Background task cleanup failed type=${error.runtimeType}');
      return (
        result: const BackgroundTaskExecutionResult.retry(),
        closed: false,
      );
    }
    return (result: result, closed: true);
  }

  void _fine(String message) {
    try {
      logger.write(BackgroundLogLevel.fine, message);
    } catch (_) {}
  }

  void _warning(String message) {
    try {
      logger.write(BackgroundLogLevel.warning, message);
    } catch (_) {}
  }
}

final class _SetupCleanupFailure implements Exception {
  final Object originalError;
  final StackTrace originalStack;

  const _SetupCleanupFailure(this.originalError, this.originalStack);
}
