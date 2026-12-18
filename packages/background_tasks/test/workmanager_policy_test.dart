import 'package:background_tasks/background_tasks.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:workmanager/workmanager.dart';

class _Platform extends WorkmanagerPlatform with MockPlatformInterfaceMixin {
  final policies = <String, ExistingPeriodicWorkPolicy?>{};

  @override
  Future<void> registerPeriodicTask(
    String uniqueName,
    String taskName, {
    Duration? frequency,
    Duration? flexInterval,
    Map<String, dynamic>? inputData,
    Duration? initialDelay,
    Constraints? constraints,
    ExistingPeriodicWorkPolicy? existingWorkPolicy,
    BackoffPolicy? backoffPolicy,
    Duration? backoffPolicyDelay,
    String? tag,
    ForegroundServiceConfig? foregroundServiceConfig,
  }) async {
    policies[uniqueName] = existingWorkPolicy;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a new interval replaces the one already scheduled', () async {
    // Creating the plugin first lets it pick its platform, which the fake
    // then replaces.
    final scheduler = WorkmanagerScheduler();
    final platform = _Platform();
    WorkmanagerPlatform.instance = platform;

    await scheduler.registerPeriodic(
      uniqueName: 'bitcoin',
      taskName: 'bitcoin-sync',
      frequency: const Duration(minutes: 30),
      requiresNetwork: true,
    );

    // KEEP would leave installed work on its old interval.
    expect(platform.policies['bitcoin'], ExistingPeriodicWorkPolicy.update);
  });

  test(
    'queries the native pending-request API for the exact identifier',
    () async {
      const channel = BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.workmanager_platform_interface.WorkmanagerHostApi.isScheduledByUniqueName',
        WorkmanagerHostApi.pigeonChannelCodec,
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const refreshId = 'com.bullbitcoin.mobile.background-refresh-id';
      messenger.setMockDecodedMessageHandler(channel, (message) async {
        expect(message, [refreshId]);
        return [true];
      });
      addTearDown(() => messenger.setMockDecodedMessageHandler(channel, null));

      expect(
        await WorkmanagerScheduler().isScheduledByUniqueName(refreshId),
        isTrue,
      );
    },
  );
}
