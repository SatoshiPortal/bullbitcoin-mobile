import 'dart:io';

import 'package:background_tasks/background_tasks.dart';
import 'package:flutter_test/flutter_test.dart';

// Security audit reproducer for https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2612
// Finding: iOS registers disabled background tasks before Dart can cancel them after initialization.
// Under the UIScene lifecycle a fresh install must register its launch handlers natively, or iOS aborts when Dart submits the first request.
// A launch handler schedules nothing: Dart still submits or cancels the refresh, and turning wallet sync off leaves pruning enabled.
// AppDelegate registers the shared refresh and a delivery-only fallback for older published installs.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Security audit #2612 startup background tasks', () {
    final appDelegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
    final registered = RegExp(r'"(com\.bullbitcoin\.mobile\.[a-z-]+)"')
        .allMatches(appDelegate)
        .map((match) => match.group(1))
        .toSet();

    test('registers only the shared refresh and the published fallback', () {
      expect(registered, {
        BackgroundTask.backgroundRefresh.id,
        BackgroundTask.logsPrune.id,
      });
    });

    test('does not explicitly register wallet or obsolete handlers', () {
      for (final task in [
        BackgroundTask.bitcoinSync,
        BackgroundTask.liquidSync,
        BackgroundTask.swapsSync,
        BackgroundTask.walletsSync,
        BackgroundTask.arkRenewal,
        BackgroundTask.swapsClaim,
      ]) {
        expect(appDelegate, isNot(contains(task.id)), reason: task.name);
      }
    });

    test('swap claims need no separate permitted identifier', () {
      expect(infoPlist, isNot(contains(BackgroundTask.swapsClaim.id)));
    });

    test('every registered task is permitted in Info.plist', () {
      for (final id in registered) {
        expect(infoPlist, contains('<string>$id</string>'), reason: id);
      }
    });

    test('both legacy identifiers remain permitted during migration', () {
      for (final task in [
        BackgroundTask.walletsSync,
        BackgroundTask.logsPrune,
      ]) {
        expect(infoPlist, contains('<string>${task.id}</string>'));
      }
    });

    test('registers the fixed refresh delay before restoring handlers', () {
      final saved = appDelegate.indexOf(
        'WorkmanagerPlugin.registerLaunchHandlers()',
      );
      final native = appDelegate.indexOf(
        'WorkmanagerPlugin.registerPeriodicTask(',
      );
      expect(native, greaterThanOrEqualTo(0));
      expect(saved, greaterThan(native));
      expect(
        appDelegate.substring(native, saved),
        contains('earliestBeginInSeconds: NSNumber(value: 900)'),
      );
      expect(
        appDelegate.indexOf(BackgroundTask.backgroundRefresh.id),
        lessThan(saved),
      );
      expect(
        appDelegate.indexOf(BackgroundTask.logsPrune.id),
        greaterThan(saved),
      );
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
