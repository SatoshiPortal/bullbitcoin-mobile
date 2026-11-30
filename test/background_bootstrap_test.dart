import 'package:background_tasks/background_tasks.dart';
import 'package:bb_mobile/background_bootstrap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart'
    show
        LegacyRescueFailure,
        LegacyRescuePresence,
        LegacyStoreProblem,
        LegacyStoreUnavailableFailure;

class _UnavailablePaths extends PathProviderPlatform {
  int calls = 0;

  @override
  Future<String?> getApplicationDocumentsPath() async {
    calls++;
    throw StateError('platform resources requested');
  }
}

class _ScriptedProbe {
  _ScriptedProbe(this.result);

  final Result<LegacyRescuePresence, LegacyRescueFailure> result;
  int calls = 0;

  Future<Result<LegacyRescuePresence, LegacyRescueFailure>> inspect() async {
    calls++;
    return result;
  }
}

Future<Result<LegacyRescuePresence, LegacyRescueFailure>> _forbiddenInspect() =>
    throw StateError('legacy probe must not run');

void main() {
  test('OFF acknowledges persisted work without opening any platform resources', () async {
    final previousPaths = PathProviderPlatform.instance;
    final paths = _UnavailablePaths();
    PathProviderPlatform.instance = paths;
    addTearDown(() => PathProviderPlatform.instance = previousPaths);
    expect(backgroundSyncAvailable, isFalse);
    // No path provider, Drift, native SDK or permission plugin is installed in
    // this test. Building any of the headless graph would fail the test.
    // Ark renewal is admitted independently of the rollout gate, so it is not part of OFF.
    for (final task in BackgroundTask.values.where(
      (task) => task != BackgroundTask.arkRenewal,
    )) {
      final runner = await bootstrapBackgroundRunner(
        task,
        clock: Stopwatch()..start(),
      );
      expect((await runner.run(task)).shouldRetry, isFalse);
      expect(runner.handlers, isEmpty);
    }
    expect(paths.calls, 0);
    // The default platform here is not Android, so the admitted ark path
    // keeps its existing behaviour and never inspects the legacy store.
    await expectLater(
      bootstrapBackgroundRunner(
        BackgroundTask.arkRenewal,
        clock: Stopwatch()..start(),
      ),
      throwsStateError,
    );
    expect(paths.calls, 1);
  });

  test(
    'a non-normal inspection defers every admitted task fail-closed',
    () async {
      final previousPaths = PathProviderPlatform.instance;
      final paths = _UnavailablePaths();
      PathProviderPlatform.instance = paths;
      addTearDown(() => PathProviderPlatform.instance = previousPaths);
      final inspections = <Result<LegacyRescuePresence, LegacyRescueFailure>>[
        const Ok(LegacyRescuePresence.legacyCandidate),
        const Ok(LegacyRescuePresence.blocked),
        const Err(LegacyStoreUnavailableFailure(LegacyStoreProblem.unreadable)),
      ];
      for (final inspection in inspections) {
        for (final task in BackgroundTask.values) {
          final probe = _ScriptedProbe(inspection);
          final runner = await bootstrapAdmittedBackgroundRunner(
            task,
            clock: Stopwatch()..start(),
            inspect: probe.inspect,
            isAndroid: true,
          );
          expect(probe.calls, 1);
          expect(runner.handlers.keys, [task]);
          expect((await runner.run(task)).shouldRetry, isTrue);
        }
      }
      expect(paths.calls, 0);
    },
  );

  test('a normal inspection proceeds to the existing admitted path', () async {
    final previousPaths = PathProviderPlatform.instance;
    final paths = _UnavailablePaths();
    PathProviderPlatform.instance = paths;
    addTearDown(() => PathProviderPlatform.instance = previousPaths);
    final probe = _ScriptedProbe(const Ok(LegacyRescuePresence.normal));
    await expectLater(
      bootstrapAdmittedBackgroundRunner(
        BackgroundTask.walletsSync,
        clock: Stopwatch()..start(),
        inspect: probe.inspect,
        isAndroid: true,
      ),
      throwsA(isA<StateError>()),
    );
    expect(probe.calls, 1);
    // The documents directory is the first platform resource the admitted
    // graph requests: reaching it proves the gate let the task through.
    expect(paths.calls, 1);
  });

  test('a non-Android platform never inspects the legacy store', () async {
    final previousPaths = PathProviderPlatform.instance;
    final paths = _UnavailablePaths();
    PathProviderPlatform.instance = paths;
    addTearDown(() => PathProviderPlatform.instance = previousPaths);
    for (final task in [
      BackgroundTask.walletsSync,
      BackgroundTask.arkRenewal,
    ]) {
      await expectLater(
        bootstrapAdmittedBackgroundRunner(
          task,
          clock: Stopwatch()..start(),
          inspect: _forbiddenInspect,
          isAndroid: false,
        ),
        throwsA(isA<StateError>()),
      );
    }
    expect(paths.calls, 2);
  });
}
