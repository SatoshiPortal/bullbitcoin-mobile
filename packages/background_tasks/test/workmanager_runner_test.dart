import 'dart:io';

import 'package:legacy_storage/coordination.dart';
import 'package:background_tasks/background_tasks.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:workmanager/workmanager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    test('wallet sync on ${platform.name} preserves its result', () async {
      debugDefaultTargetPlatformOverride = platform;
      final events = <String>[];
      final logger = _Logger(events);
      final runner = await BackgroundTaskRunner.forTask(
        task: BackgroundTask.walletsSync,
        logger: logger,
        intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
        tasks: {
          BackgroundTask.walletsSync: (resources) async {
            resources.onClose(() async {
              await Future<void>.value();
              events.add('close');
            });
            return () async {
              events.add('wallet');
              return const BackgroundTaskExecutionResult.success();
            };
          },
        },
        pruneLogsAfterWalletSync: () async {
          events.add('prune');
          throw Exception('pruning failed');
        },
      );

      expect(
        (await runner.run(BackgroundTask.walletsSync)).status,
        BackgroundTaskExecutionStatus.success,
      );
      expect(events, [
        'wallet',
        'flush',
        'close',
        if (platform == TargetPlatform.iOS) 'prune',
        'flush',
      ]);
      expect(
        logger.messages.where((message) => message.contains('pruning failed')),
        hasLength(platform == TargetPlatform.iOS ? 1 : 0),
      );
    });
  }

  for (final closeFails in [false, true]) {
    test(
      closeFails
          ? 'iOS skips log pruning when wallet cleanup fails'
          : 'iOS prunes logs after sync exhausts the budget',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final clock = _InvocationClock();
        final events = <String>[];
        final completed = await mapBackgroundTaskResult(
          BackgroundTask.walletsSync.id,
          (task) => BackgroundTaskRunner.forTask(
            task: task,
            logger: _Logger(),
            intervals:
                const SharedPreferencesBackgroundSyncIntervalRepository(),
            tasks: {
              task: (resources) async {
                resources.onClose(() {
                  events.add('close');
                  if (closeFails) throw Exception('cleanup failed');
                  expect(resources.remainingBudget, Duration.zero);
                  expect(resources.mayAdmitNextStage, isFalse);
                });
                return () async {
                  expect(resources.mayAdmitNextStage, isTrue);
                  events.add('wallet');
                  clock.elapsed = backgroundRunBudget;
                  expect(resources.remainingBudget, Duration.zero);
                  return const BackgroundTaskExecutionResult.success();
                };
              },
            },
            pruneLogsAfterWalletSync: () async {
              events.add('prune');
              return const BackgroundTaskExecutionResult.success();
            },
          ),
          invocationClock: clock,
        );
        expect(completed, !closeFails);
        expect(events, ['wallet', 'close', if (!closeFails) 'prune']);
      },
    );
  }

  for (final failCancellation in [false, true]) {
    test(
      'residual iOS prune runs with cancellation failure=$failCancellation',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final events = <String>[];
        Workmanager();
        final previous = WorkmanagerPlatform.instance;
        WorkmanagerPlatform.instance = _WorkmanagerPlatform(
          events,
          failCancellation,
        );
        addTearDown(() => WorkmanagerPlatform.instance = previous);

        final completed = await mapBackgroundTaskResult(
          BackgroundTask.logsPrune.id,
          (task) async => BackgroundTaskRunner(
            logger: _Logger(),
            handlers: {
              task: () async {
                events.add('prune logs');
                return const BackgroundTaskExecutionResult.success();
              },
            },
          ),
        );
        expect(completed, isTrue);
        expect(events, ['cancel ${BackgroundTask.logsPrune.id}', 'prune logs']);
      },
    );
  }

  test(
    'persisted Off acknowledges wallet callback before building its graph',
    () async {
      expect(
        await const SharedPreferencesBackgroundSyncIntervalRepository().write(
          BackgroundSyncInterval.off,
        ),
        isA<Ok>(),
      );
      final logger = _Logger();
      final runner = await BackgroundTaskRunner.forTask(
        task: BackgroundTask.walletsSync,
        logger: logger,
        intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
        tasks: {
          BackgroundTask.walletsSync: (_) async =>
              fail('wallet graph opened after opt-out'),
        },
      );
      expect(
        (await runner.run(BackgroundTask.walletsSync)).shouldRetry,
        isFalse,
      );
      expect(runner.handlers, isEmpty);
      expect(
        logger.messages,
        contains('Background admission stopped: category=opt_out'),
      );
    },
  );

  test('unknown and obsolete tasks never build a graph', () async {
    for (final task in ['unknown', BackgroundTask.swapsSync.id]) {
      var bootstrapped = false;
      expect(
        await mapBackgroundTaskResult(task, (_) async {
          bootstrapped = true;
          throw StateError('must not bootstrap');
        }),
        isTrue,
      );
      expect(bootstrapped, isFalse);
    }
  });

  test('selects the log task before opening resources', () async {
    final events = <String>[];
    final result = await mapBackgroundTaskResult(
      BackgroundTask.logsPrune.id,
      (task) => BackgroundTaskRunner.forTask(
        task: task,
        logger: _Logger(),
        intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
        tasks: {
          BackgroundTask.walletsSync: (_) async {
            fail('wallet graph opened for log pruning');
          },
          BackgroundTask.logsPrune: (resources) async {
            events.add('open logs');
            resources.onClose(() => events.add('close logs'));
            return () async {
              events.add('prune');
              return const BackgroundTaskExecutionResult.success();
            };
          },
        },
      ),
    );
    expect(result, isTrue);
    expect(events, ['open logs', 'prune', 'close logs']);
  });

  test('partial startup unwinds in reverse even when disposal fails', () async {
    final events = <String>[];
    final startupFailure = Exception('startup');
    await expectLater(
      BackgroundTaskRunner.forTask(
        task: BackgroundTask.walletsSync,
        logger: _Logger(),
        intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
        tasks: {
          BackgroundTask.walletsSync: (resources) async {
            resources.onClose(() => events.add('catalog'));
            resources.onClose(() {
              events.add('connection');
              throw Exception('dispose');
            });
            resources.onClose(() => events.add('queue'));
            throw startupFailure;
          },
        },
      ),
      throwsA(same(startupFailure)),
    );
    expect(events, ['queue', 'connection', 'catalog']);
  });

  test(
    'dispatcher retries when a successful task cannot close its resources',
    () async {
      expect(
        await mapBackgroundTaskResult(
          BackgroundTask.logsPrune.id,
          (_) async => BackgroundTaskRunner(
            logger: _Logger(),
            handlers: {
              BackgroundTask.logsPrune: () async =>
                  const BackgroundTaskExecutionResult.success(),
            },
            onFinished: () async {
              throw const LifecycleException('resources_still_open');
            },
          ),
        ),
        isFalse,
      );
    },
  );

  test(
    'failed native cleanup retains admission through generic resource cleanup',
    () async {
      final directory = await Directory.systemTemp.createTemp('worker-lease-');
      final gate = NativeFileGate(File('${directory.path}/gate'));
      final admission = await gate.acquire(
        exclusive: false,
        timeout: Duration.zero,
      ) as RuntimeAdmission;
      var live = true;
      final result = await mapBackgroundTaskResult(
        BackgroundTask.logsPrune.id,
        (task) => BackgroundTaskRunner.forTask(
          task: task,
          logger: _Logger(),
          admission: admission,
          intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
          tasks: {
            task: (resources) async {
              resources.onClose(() {
                if (live) throw const LifecycleException('handle_alive');
              });
              return () async => const BackgroundTaskExecutionResult.success();
            },
          },
        ),
      );
      expect(result, isFalse);
      await expectLater(
        gate.acquire(exclusive: true, timeout: Duration.zero),
        throwsA(isA<LifecycleException>()),
      );
      live = false;
      await LifecycleAdmission.retryQuarantined();
      await (await gate.acquire(
        exclusive: true,
        timeout: Duration.zero,
      )).close();
      await directory.delete(recursive: true);
    },
  );

  test('cleanup is idempotent and rejects late registration', () async {
    final resources = BackgroundTaskResources();
    var closes = 0;
    resources.onClose(() => closes++);
    await resources.close();
    await resources.close();
    expect(closes, 1);
    expect(() => resources.onClose(() {}), throwsStateError);
  });
}

final class _Logger implements BackgroundTaskLoggerPort {
  final messages = <String>[];
  final List<String>? events;

  _Logger([this.events]);

  @override
  void write(BackgroundLogLevel level, String message) => messages.add(message);
  @override
  Future<void> flush() async {
    events?.add('flush');
  }
}

final class _InvocationClock extends Stopwatch {
  @override
  Duration elapsed = Duration.zero;
}

class _WorkmanagerPlatform extends WorkmanagerPlatform
    with MockPlatformInterfaceMixin {
  final List<String> events;
  final bool failCancellation;

  _WorkmanagerPlatform(this.events, this.failCancellation);

  @override
  Future<void> cancelByUniqueName(String uniqueName) async {
    events.add('cancel $uniqueName');
    if (failCancellation) throw Exception('cancellation failed');
  }
}
