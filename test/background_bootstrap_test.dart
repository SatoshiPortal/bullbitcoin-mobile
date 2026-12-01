import 'package:background_tasks/background_tasks.dart';
import 'package:bb_mobile/background_bootstrap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _UnavailablePaths extends PathProviderPlatform {
  int calls = 0;

  @override
  Future<String?> getApplicationDocumentsPath() async {
    calls++;
    throw StateError('platform resources requested');
  }
}

/// The background classification production asks of the feature. It is a
/// seam here: the policy itself belongs to `features/legacy_rescue`, so this
/// composition test scripts the answer instead of re-testing the decision.
class _ScriptedDeferral {
  _ScriptedDeferral(this.defer);

  final bool defer;
  int calls = 0;

  Future<bool> mustDefer() async {
    calls++;
    return defer;
  }
}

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
    'a deferring classification retries every admitted task fail-closed',
    () async {
      final previousPaths = PathProviderPlatform.instance;
      final paths = _UnavailablePaths();
      PathProviderPlatform.instance = paths;
      addTearDown(() => PathProviderPlatform.instance = previousPaths);
      for (final task in BackgroundTask.values) {
        final deferral = _ScriptedDeferral(true);
        final runner = await bootstrapAdmittedBackgroundRunner(
          task,
          clock: Stopwatch()..start(),
          mustDefer: deferral.mustDefer,
        );
        expect(deferral.calls, 1);
        expect(runner.handlers.keys, [task]);
        expect((await runner.run(task)).shouldRetry, isTrue);
      }
      expect(paths.calls, 0);
    },
  );

  test('a normal store proceeds to the existing admitted path', () async {
    final previousPaths = PathProviderPlatform.instance;
    final paths = _UnavailablePaths();
    PathProviderPlatform.instance = paths;
    addTearDown(() => PathProviderPlatform.instance = previousPaths);
    final deferral = _ScriptedDeferral(false);
    await expectLater(
      bootstrapAdmittedBackgroundRunner(
        BackgroundTask.walletsSync,
        clock: Stopwatch()..start(),
        mustDefer: deferral.mustDefer,
      ),
      throwsA(isA<StateError>()),
    );
    expect(deferral.calls, 1);
    // The documents directory is the first platform resource the admitted
    // graph requests: reaching it proves the gate let the task through.
    expect(paths.calls, 1);
  });
}
