import 'dart:io';

import 'package:background_tasks/background_tasks.dart';
import 'package:flutter_test/flutter_test.dart';

// Security audit reproducer for https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2612
// Finding: iOS registers disabled background tasks before Dart can cancel them after initialization.
// Under the UIScene lifecycle a fresh install must register its launch handlers natively, or iOS aborts when Dart submits the first request.
// A launch handler schedules nothing: Dart still submits or cancels each task, and the background runner refuses work when the rollout gate is off or the user chose no interval.
// AppDelegate explicitly registers only the fresh-install wallet refresh; the plugin restores saved handlers on upgrade.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Security audit #2612 startup background tasks', () {
    final appDelegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
    final registered = RegExp(r'"(com\.bullbitcoin\.mobile\.[a-z-]+)"')
        .allMatches(appDelegate)
        .map((match) => match.group(1))
        .toSet();

    test('registers only wallet sync on a fresh iOS install', () {
      expect(registered, {BackgroundTask.walletsSync.id});
    });

    test('never registers legacy or Android-only tasks natively', () {
      for (final task in [
        BackgroundTask.bitcoinSync,
        BackgroundTask.liquidSync,
        BackgroundTask.swapsSync,
        BackgroundTask.arkRenewal,
      ]) {
        expect(appDelegate, isNot(contains(task.id)), reason: task.name);
      }
    });

    test('wallet sync and legacy log pruning are permitted in Info.plist', () {
      final permitted = RegExp(
        r'<key>BGTaskSchedulerPermittedIdentifiers</key>\s*<array>([\s\S]*?)</array>',
      ).firstMatch(infoPlist)?.group(1);
      for (final task in [
        BackgroundTask.walletsSync,
        BackgroundTask.logsPrune,
      ]) {
        expect(permitted, contains('<string>${task.id}</string>'));
      }
    });

    // The plugin keeps the delay from the first registration in a launch, so the saved one must come first.
    test('saved launch handlers are registered before the native list', () {
      final saved = appDelegate.indexOf(
        'WorkmanagerPlugin.registerLaunchHandlers()',
      );
      final native = appDelegate.indexOf(
        'WorkmanagerPlugin.registerPeriodicTask(withIdentifier:',
      );
      expect(saved, greaterThanOrEqualTo(0));
      expect(native, greaterThan(saved));
    });

    test('legacy cancellation starts after the first successful app frame', () {
      final bootstrap = File('lib/bootstrap.dart').readAsStringSync();
      final initialization = File('lib/init.dart').readAsStringSync();
      expect(
        bootstrap,
        matches(
          RegExp(
            r'await Bull\.init\([\s\S]*?runApp\(const BullBitcoinWalletApp\(\)\);'
            r'\s*WidgetsBinding\.instance\.addPostFrameCallback\(\(_\)\s*\{'
            r'\s*unawaited\(Bull\.startBackgroundWork\(\)\);',
          ),
        ),
      );
      final postFrame = initialization.split(
        'static Future<void> startBackgroundWork()',
      );
      expect(postFrame, hasLength(2));
      expect(postFrame.first, isNot(contains('BackgroundSchedule>().apply()')));
      final preparation = postFrame.last.indexOf(
        'await prepareBackgroundWalletStores(',
      );
      final cancellation = postFrame.last.indexOf(
        'await locator<BackgroundSchedule>().apply();',
      );
      expect(preparation, greaterThanOrEqualTo(0));
      expect(cancellation, greaterThan(preparation));
    });
  });
}
