import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screen_privacy/screen_privacy.dart';

class _Reporter implements LoggerReporter {
  final exceptions = <Object>[];
  final messages = <String?>[];
  final categories = <ReportCategory>[];

  @override
  void reportError({
    String? message,
    required Object exception,
    required StackTrace stackTrace,
    required ReportCategory category,
  }) {
    messages.add(message);
    exceptions.add(exception);
    categories.add(category);
  }

  @override
  Future<void> reportShout({
    required String message,
    Object? exception,
    StackTrace? stackTrace,
    ReportCategory? category,
  }) async {}
}

/// The `no_screenshot` plugin flips the OS capture flag through this method
/// channel. We record the last method it received to assert what the
/// reference-counted controller decided.
const _channel = MethodChannel('com.flutterplaza.no_screenshot_methods');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final controller = ScreenCaptureProtection.instance;
  String? lastCall;
  // What the fake plugin answers to screenshotOff: true, false, or a throw.
  Object answer = true;
  Object unblockAnswer = true;

  setUp(() async {
    lastCall = null;
    answer = true;
    unblockAnswer = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          lastCall = call.method;
          final response = call.method == 'screenshotOff'
              ? answer
              : unblockAnswer;
          if (response case final Exception e) throw e;
          return response;
        });

    // The controller is a process-wide singleton, so normalise it to a known
    // baseline before each test: preference on, no screens acquired. release()
    // is clamped at zero, so over-releasing is a safe way to drain the count.
    for (var i = 0; i < 100; i++) {
      await controller.release();
    }
    controller.enabledByUser = true;
    await pumpEventQueue();
    lastCall = null;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('protects while at least one screen is mounted', () async {
    await controller.acquire();
    expect(lastCall, 'screenshotOff');
  });

  test('only clears protection once the last screen is gone', () async {
    await controller.acquire();
    await controller.acquire();

    lastCall = null;
    await controller.release();
    // Still one screen mounted: must stay protected.
    expect(lastCall, 'screenshotOff');

    await controller.release();
    // Last screen gone: protection lifted.
    expect(lastCall, 'screenshotOn');
  });

  test('does not protect when the user has opted out', () async {
    controller.enabledByUser = false;
    await pumpEventQueue();
    lastCall = null;

    await controller.acquire();
    expect(lastCall, 'screenshotOn');
  });

  test('opting out while a protected screen is mounted lifts protection '
      'immediately', () async {
    await controller.acquire();
    expect(lastCall, 'screenshotOff');

    controller.enabledByUser = false;
    await pumpEventQueue();
    expect(lastCall, 'screenshotOn');
  });

  test('opting back in re-applies protection to a mounted screen', () async {
    await controller.acquire();
    controller.enabledByUser = false;
    await pumpEventQueue();
    expect(lastCall, 'screenshotOn');

    controller.enabledByUser = true;
    await pumpEventQueue();
    expect(lastCall, 'screenshotOff');
  });

  group('awaited user preference synchronization', () {
    test('applies the default even without acquired screens', () async {
      expect(controller.enabledByUser, isTrue);

      expect(await controller.setEnabledByUser(true), isTrue);
      expect(lastCall, 'screenshotOn');
    });

    test('reapplies protection with an acquired screen', () async {
      expect(await controller.acquire(), isTrue);
      lastCall = null;

      expect(await controller.setEnabledByUser(true), isTrue);
      expect(lastCall, 'screenshotOff');
    });

    for (final (name, response) in <(String, Object)>[
      ('refuses', false),
      ('throws', PlatformException(code: 'no-window')),
    ]) {
      test('revokes permission when the platform $name to block', () async {
        expect(await controller.acquire(), isTrue);
        answer = response;

        expect(await controller.setEnabledByUser(true), isFalse);
        expect(lastCall, 'screenshotOff');
        expect(controller.permitsSecret, isFalse);
      });

      test('reports failure when the platform $name to unblock', () async {
        expect(await controller.acquire(), isTrue);
        unblockAnswer = response;

        expect(await controller.setEnabledByUser(false), isFalse);
        expect(lastCall, 'screenshotOn');
        expect(controller.enabledByUser, isFalse);
        expect(controller.permitsSecret, isTrue);
        expect(await controller.acquire(), isTrue);
        expect(await controller.resync(), isTrue);
        expect(controller.permitsSecret, isTrue);
      });
    }
  });

  group('the verdict a secret screen waits for', () {
    test('is true once capture blocking is in effect', () async {
      expect(await controller.acquire(), isTrue);
    });

    test('is false when the platform refuses', () async {
      answer = false;

      expect(await controller.acquire(), isFalse);
    });

    test('is false when the platform throws', () async {
      answer = PlatformException(code: 'no-window');

      expect(await controller.acquire(), isFalse);
    });

    test('is true when the user turned protection off', () async {
      controller.enabledByUser = false;
      await pumpEventQueue();
      answer = false;

      expect(await controller.acquire(), isTrue);
    });

    test('a retry after a refusal can succeed', () async {
      answer = false;
      expect(await controller.acquire(), isFalse);

      answer = true;
      expect(await controller.resync(), isTrue);
    });
  });

  group('bull_logger routing', () {
    test('platform throw reports error type through bull_logger', () async {
      final directory = await Directory.systemTemp.createTemp(
        'screen-privacy-log-',
      );
      final reporter = _Reporter();
      addTearDown(() async {
        await log.flush();
        log = Logger.replace(directory: Directory.current);
        await directory.delete(recursive: true);
      });
      log = Logger.replace(directory: directory, reporter: reporter);

      answer = PlatformException(
        code: 'no-window',
        message: 'sentinel-platform-secret',
      );
      expect(await controller.acquire(), isFalse);
      await log.flush();

      final lines = await log.readLogs();
      expect(lines.join('\n'), isNot(contains('sentinel-platform-secret')));
      expect(lines.join('\n'), contains('PlatformException'));
      expect(reporter.exceptions, [isA<PlatformException>()]);
      expect(reporter.messages, [
        'screen_privacy: failed to enable capture blocking',
      ]);
      expect(reporter.categories, [ReportCategory.error]);
    });

    test('platform refusal logs warning without invoking reporter', () async {
      final directory = await Directory.systemTemp.createTemp(
        'screen-privacy-warn-',
      );
      final reporter = _Reporter();
      addTearDown(() async {
        await log.flush();
        log = Logger.replace(directory: Directory.current);
        await directory.delete(recursive: true);
      });
      log = Logger.replace(directory: directory, reporter: reporter);

      answer = false;
      expect(await controller.acquire(), isFalse);
      await log.flush();

      final lines = await log.readLogs();
      expect(lines.join('\n'), contains('WARNING'));
      expect(
        lines.join('\n'),
        contains(
          'screen_privacy: capture blocking was refused by the platform',
        ),
      );
      expect(reporter.exceptions, isEmpty);
    });
  });
}
