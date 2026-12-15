import 'dart:io';

import 'package:legacy_storage/coordination.dart';
import 'package:background_tasks/background_tasks.dart';
import 'package:background_tasks/src/background_rollout.dart'
    show BackgroundTaskPlatform;
import 'package:background_tasks/src/data/wallet_attempt_repository.dart';
import 'package:background_tasks/src/data/workmanager_runner.dart'
    show mapBackgroundTaskResultForTesting;
import 'package:bull_logger/bull_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:primitives/primitives.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final task in [BackgroundTask.walletsSync, BackgroundTask.swapsClaim]) {
    test(
      'persisted Off acknowledges ${task.name} before building its graph',
      () async {
        expect(
          await const SharedPreferencesBackgroundSyncIntervalRepository().write(
            BackgroundSyncInterval.off,
          ),
          isA<Ok>(),
        );
        final logger = _Logger();
        final runner = await BackgroundTaskRunner.forTask(
          task: task,
          logger: logger,
          intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
          tasks: {task: (_) async => fail('graph opened after opt-out')},
        );
        expect((await runner.run(task)).shouldRetry, isFalse);
        expect(runner.handlers, isEmpty);
        expect(
          logger.messages,
          contains('Background admission stopped: category=opt_out'),
        );
      },
    );
  }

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

  test(
    'partial startup unwinds in reverse and logs the original failure',
    () async {
      final events = <String>[];
      const startupFailure = FileSystemException('startup');
      final previous = log.dir;
      final directory = await Directory.systemTemp.createTemp(
        'background-startup-',
      );
      log = Logger.replace(directory: directory);
      addTearDown(() async {
        await log.flush();
        log = Logger.replace(directory: previous);
        await directory.delete(recursive: true);
      });
      expect(
        await mapBackgroundTaskResultForTesting(
          BackgroundTask.walletsSync.id,
          (task) => BackgroundTaskRunner.forTask(
            task: task,
            logger: _Logger(),
            intervals:
                const SharedPreferencesBackgroundSyncIntervalRepository(),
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
          targetPlatform: BackgroundTaskPlatform.android,
        ),
        isFalse,
      );
      expect(events, ['queue', 'connection', 'catalog']);
      expect(
        await log.readLogs(),
        anyElement(
          contains(
            'Background startup failed type=${startupFailure.runtimeType}',
          ),
        ),
      );
    },
  );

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

  group('iOS refresh', () {
    late List<String> events;
    late _RefreshScheduler scheduler;
    late _Clock clock;
    late DateTime now;
    late Future<BackgroundTaskRunner> Function(BackgroundTask) bootstrap;
    late bool pruneFails;
    late bool pruneCleanupFails;
    late bool pruneSetupFails;
    late bool pruneConsumesBudget;
    late bool claimsRetry;
    late bool claimsCleanupFails;
    late Duration claimsSetupTime;
    late List<Duration> jobBudgets;
    late bool walletAdmitted;
    late bool walletRetries;
    late bool walletCleanupFails;
    late Duration walletSetupTime;
    late BackgroundSyncInterval? intervalDuringWalletSetup;
    const intervals = SharedPreferencesBackgroundSyncIntervalRepository();
    const attempts = WalletAttemptRepository();
    const claimsEvents = ['open claims', 'claims', 'close claims'];

    Future<bool> wake({String? taskName, bool rolloutEnabled = true}) =>
        mapBackgroundTaskResultForTesting(
          taskName ?? BackgroundTask.backgroundRefresh.id,
          bootstrap,
          targetPlatform: BackgroundTaskPlatform.ios,
          clock: clock,
          deliveryStartedAt: now,
          scheduler: scheduler,
          rolloutEnabled: rolloutEnabled,
        );

    setUp(() {
      events = [];
      scheduler = _RefreshScheduler(events);
      clock = _Clock();
      now = DateTime.utc(2026, 12, 15);
      pruneFails = false;
      pruneCleanupFails = false;
      pruneSetupFails = false;
      pruneConsumesBudget = false;
      claimsRetry = false;
      claimsCleanupFails = false;
      claimsSetupTime = Duration.zero;
      jobBudgets = [];
      walletAdmitted = true;
      walletRetries = false;
      walletCleanupFails = false;
      walletSetupTime = Duration.zero;
      intervalDuringWalletSetup = null;
      bootstrap = (task) => BackgroundTaskRunner.forTask(
        task: task,
        logger: _Logger(),
        intervals: const SharedPreferencesBackgroundSyncIntervalRepository(),
        tasks: {
          BackgroundTask.logsPrune: (resources) async {
            events.add('open logs');
            resources.onClose(() {
              events.add('close logs');
              if (pruneCleanupFails) {
                throw const LifecycleException('resources_still_open');
              }
            });
            if (pruneSetupFails) throw const FileSystemException('setup');
            return () async {
              events.add('prune');
              if (pruneConsumesBudget) {
                clock.elapsedValue = const Duration(seconds: 20);
              }
              if (pruneFails) throw const FileSystemException('prune');
              return const BackgroundTaskExecutionResult.success();
            };
          },
          BackgroundTask.swapsClaim: (resources) async {
            events.add('open claims');
            resources.onClose(() {
              events.add('close claims');
              if (claimsCleanupFails) {
                throw const LifecycleException('resources_still_open');
              }
            });
            clock.elapsedValue += claimsSetupTime;
            return () async {
              events.add('claims');
              jobBudgets.add(resources.remainingBudget);
              return claimsRetry
                  ? const BackgroundTaskExecutionResult.retry()
                  : const BackgroundTaskExecutionResult.success();
            };
          },
          BackgroundTask.walletsSync: (resources) async {
            events.add('open wallet');
            resources.onClose(() {
              events.add('close wallet');
              if (walletCleanupFails) throw Exception('wallet cleanup');
            });
            now = now.add(walletSetupTime);
            final change = intervalDuringWalletSetup;
            if (change != null) {
              expect(await intervals.write(change), isA<Ok>());
            }
            return () async {
              jobBudgets.add(resources.remainingBudget);
              if (walletAdmitted) {
                final admission = await resources.admitWalletAttempt();
                if (admission case Err()) {
                  return const BackgroundTaskExecutionResult.retry();
                }
                if (admission case Ok(value: true)) events.add('wallet');
              }
              return walletRetries
                  ? const BackgroundTaskExecutionResult.retry()
                  : const BackgroundTaskExecutionResult.success();
            };
          },
        },
      );
    });

    test(
      'iOS refresh closes prune, claims and the due wallet in order',
      () async {
        claimsSetupTime = const Duration(seconds: 4);
        expect(await wake(), isTrue);
        expect(events, [
          'open logs',
          'prune',
          'close logs',
          ...claimsEvents,
          'open wallet',
          'wallet',
          'close wallet',
        ]);
        expect(jobBudgets, [
          const Duration(seconds: 16),
          const Duration(seconds: 16),
        ]);
      },
    );

    test(
      'Off leaves pruning enabled without constructing claims or a wallet',
      () async {
        expect(
          await const SharedPreferencesBackgroundSyncIntervalRepository().write(
            BackgroundSyncInterval.off,
          ),
          isA<Ok>(),
        );
        expect(await wake(), isTrue);
        expect(events, ['open logs', 'prune', 'close logs']);
      },
    );

    test(
      'claims still run before the configured wallet interval has elapsed',
      () async {
        expect(
          await const SharedPreferencesBackgroundSyncIntervalRepository().write(
            BackgroundSyncInterval.minutes30,
          ),
          isA<Ok>(),
        );
        expect(await wake(), isTrue);
        events.clear();
        now = now.add(const Duration(minutes: 29));
        expect(await wake(), isTrue);
        expect(events, ['open logs', 'prune', 'close logs', ...claimsEvents]);
        events.clear();
        now = now.add(const Duration(minutes: 1));
        expect(await wake(), isTrue);
        expect(events, contains('wallet'));
      },
    );

    test('a clock rollback does not suppress wallet work', () async {
      expect(await wake(), isTrue);
      events.clear();
      now = now.subtract(const Duration(minutes: 1));
      expect(await wake(), isTrue);
      expect(events, contains('wallet'));
    });

    test('a deferred wallet attempt does not consume the interval', () async {
      walletAdmitted = false;
      expect(await wake(), isTrue);
      expect(events, isNot(contains('wallet')));
      events.clear();
      walletAdmitted = true;
      expect(await wake(), isTrue);
      expect(events, contains('wallet'));
    });

    test(
      'a retryable wallet attempt can run again at the same delivery time',
      () async {
        walletRetries = true;
        expect(await wake(), isFalse);
        expect(events, contains('wallet'));

        events.clear();
        walletRetries = false;
        expect(await wake(), isTrue);
        expect(events, contains('wallet'));
      },
    );

    test('failed wallet cleanup restores the previous attempt', () async {
      final previous = now.subtract(const Duration(hours: 2));
      expect(await attempts.record(previous), isA<Ok>());
      walletCleanupFails = true;

      expect(await wake(), isFalse);
      expect(events, containsAllInOrder(['wallet', 'close wallet']));
      expect(
        await attempts.read(),
        isA<Ok<DateTime?, BackgroundTasksFailure>>().having(
          (result) => result.value,
          'last attempt',
          previous,
        ),
      );
    });

    test(
      'wallet is due at the next 15-minute delivery despite setup time',
      () async {
        expect(
          await intervals.write(BackgroundSyncInterval.minutes15),
          isA<Ok>(),
        );
        final firstDelivery = now;
        walletSetupTime = const Duration(seconds: 5);
        expect(await wake(), isTrue);
        final firstStamp = await attempts.read();

        events.clear();
        final secondDelivery = firstDelivery.add(const Duration(minutes: 15));
        now = secondDelivery;
        walletSetupTime = const Duration(seconds: 2);
        expect(await wake(), isTrue);
        expect(events, contains('wallet'));
        expect(
          firstStamp,
          isA<Ok<DateTime?, BackgroundTasksFailure>>().having(
            (result) => result.value,
            'last attempt',
            firstDelivery,
          ),
        );
        expect(
          await attempts.read(),
          isA<Ok<DateTime?, BackgroundTasksFailure>>().having(
            (result) => result.value,
            'last attempt',
            secondDelivery,
          ),
        );
      },
    );

    test('budget exhaustion prevents claims and wallet setup but still closes logs', () async {
      pruneConsumesBudget = true;
      expect(await wake(), isTrue);
      expect(events, ['open logs', 'prune', 'close logs']);
    });

    test(
      'budget exhausted during claims setup closes claims without running them',
      () async {
        claimsSetupTime = const Duration(seconds: 20);
        expect(await wake(), isTrue);
        expect(events, [
          'open logs',
          'prune',
          'close logs',
          'open claims',
          'close claims',
        ]);
      },
    );

    test(
      'retryable claims still allow the wallet after confirmed cleanup',
      () async {
        claimsRetry = true;
        expect(await wake(), isFalse);
        expect(
          events,
          containsAllInOrder([...claimsEvents, 'open wallet', 'wallet']),
        );
      },
    );

    test('an uncertain claims close stops the wallet', () async {
      claimsCleanupFails = true;
      expect(await wake(), isFalse);
      expect(events, ['open logs', 'prune', 'close logs', ...claimsEvents]);
    });

    test('iOS does not run a standalone swap claims delivery', () async {
      expect(await wake(taskName: BackgroundTask.swapsClaim.id), isTrue);
      expect(events, isEmpty);
    });

    test(
      'budget exhausted during bootstrap skips pruning and wallet work',
      () async {
        final originalBootstrap = bootstrap;
        bootstrap = (task) async {
          final runner = await originalBootstrap(task);
          clock.elapsedValue = const Duration(seconds: 20);
          return runner;
        };

        expect(await wake(), isTrue);
        expect(events, ['open logs', 'close logs']);
        expect(
          await attempts.read(),
          isA<Ok<DateTime?, BackgroundTasksFailure>>().having(
            (result) => result.value,
            'last attempt',
            isNull,
          ),
        );
      },
    );

    test('an uncertain close stops the refresh', () async {
      pruneCleanupFails = true;
      expect(await wake(), isFalse);
      expect(events, ['open logs', 'prune', 'close logs']);
    });

    test('failed cleanup during prune setup stops the refresh', () async {
      pruneSetupFails = true;
      pruneCleanupFails = true;
      expect(await wake(), isFalse);
      expect(events, ['open logs', 'close logs']);
    });

    test(
      'prune setup failure with confirmed cleanup still allows wallet work',
      () async {
        pruneSetupFails = true;
        expect(await wake(), isFalse);
        expect(events, [
          'open logs',
          'close logs',
          ...claimsEvents,
          'open wallet',
          'wallet',
          'close wallet',
        ]);
      },
    );

    test(
      'a longer interval during setup skips and does not record wallet work',
      () async {
        expect(
          await intervals.write(BackgroundSyncInterval.minutes15),
          isA<Ok>(),
        );
        final lastAttempt = now.subtract(const Duration(hours: 1));
        expect(await attempts.record(lastAttempt), isA<Ok>());
        intervalDuringWalletSetup = BackgroundSyncInterval.hours24;

        expect(await wake(), isTrue);
        expect(events, containsAllInOrder(['open wallet', 'close wallet']));
        expect(events, isNot(contains('wallet')));
        expect(
          await attempts.read(),
          isA<Ok<DateTime?, BackgroundTasksFailure>>().having(
            (result) => result.value,
            'last attempt',
            lastAttempt,
          ),
        );
      },
    );

    test('Off during setup skips and does not record wallet work', () async {
      intervalDuringWalletSetup = BackgroundSyncInterval.off;

      expect(await wake(), isTrue);
      expect(events, containsAllInOrder(['open wallet', 'close wallet']));
      expect(events, isNot(contains('wallet')));
      expect(
        await attempts.read(),
        isA<Ok<DateTime?, BackgroundTasksFailure>>().having(
          (result) => result.value,
          'last attempt',
          isNull,
        ),
      );
    });

    test(
      'prune failure does not skip a due wallet after successful cleanup',
      () async {
        pruneFails = true;
        expect(await wake(), isFalse);
        expect(
          events,
          containsAllInOrder(['close logs', 'wallet', 'close wallet']),
        );
      },
    );

    for (final legacy in [
      BackgroundTask.walletsSync,
      BackgroundTask.logsPrune,
    ]) {
      test(
        '${legacy.name} cancels its rearm and runs prune, claims and the due wallet',
        () async {
          scheduler.pending.add(legacy.id);
          expect(await wake(taskName: legacy.id), isTrue);
          expect(events.first, 'cancel:${legacy.id}');
          expect(scheduler.pending, {BackgroundTask.backgroundRefresh.id});
          expect(events.where((event) => event.startsWith('register:')), [
            'register:${BackgroundTask.backgroundRefresh.id}',
          ]);
          expect(
            events.skip(
              events.indexOf(
                    'register:${BackgroundTask.backgroundRefresh.id}',
                  ) +
                  1,
            ),
            [
              'open logs',
              'prune',
              'close logs',
              ...claimsEvents,
              'open wallet',
              'wallet',
              'close wallet',
            ],
          );
        },
      );
    }

    test('closed rollout drains a legacy rearm without running jobs', () async {
      final legacy = BackgroundTask.logsPrune.id;
      scheduler.pending.add(legacy);
      expect(await wake(taskName: legacy, rolloutEnabled: false), isTrue);
      expect(events.first, 'cancel:$legacy');
      expect(events, contains('cancel:${BackgroundTask.backgroundRefresh.id}'));
      expect(scheduler.pending, isEmpty);
      expect(events.every((event) => event.startsWith('cancel:')), isTrue);
    });

    test(
      'closed rollout does not open claims on the shared delivery',
      () async {
        expect(await wake(rolloutEnabled: false), isTrue);
        expect(events.every((event) => event.startsWith('cancel:')), isTrue);
      },
    );
  });

  test('the shared refresh does not dispatch Android work', () async {
    expect(
      await mapBackgroundTaskResultForTesting(
        BackgroundTask.backgroundRefresh.id,
        (_) async => fail('must not bootstrap'),
        targetPlatform: BackgroundTaskPlatform.android,
      ),
      isTrue,
    );
  });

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

final class _RefreshScheduler implements BackgroundTaskSchedulerPort {
  final List<String> events;
  final pending = <String>{};

  _RefreshScheduler(this.events);

  @override
  Future<void> initialize(BackgroundTaskDispatcher dispatcher) async =>
      fail('a delivered request already has a dispatcher');

  @override
  Future<void> cancelByUniqueName(String uniqueName) async {
    events.add('cancel:$uniqueName');
    pending.remove(uniqueName);
  }

  @override
  Future<bool> isScheduledByUniqueName(String uniqueName) async =>
      pending.contains(uniqueName);

  @override
  Future<void> registerPeriodic({
    required String uniqueName,
    required String taskName,
    required Duration frequency,
    required bool requiresNetwork,
    Duration? initialDelay,
  }) async {
    expect(pending.difference({uniqueName}), isEmpty);
    expect(initialDelay, const Duration(minutes: 15));
    events.add('register:$uniqueName');
    pending.add(uniqueName);
  }
}

final class _Clock implements Stopwatch {
  Duration elapsedValue = Duration.zero;

  @override
  Duration get elapsed => elapsedValue;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Logger implements BackgroundTaskLoggerPort {
  final messages = <String>[];
  @override
  void write(BackgroundLogLevel level, String message) => messages.add(message);
  @override
  Future<void> flush() async {}
}
