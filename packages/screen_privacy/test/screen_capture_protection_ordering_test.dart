import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screen_privacy/screen_privacy.dart';

/// The `no_screenshot` plugin flips the OS capture flag through this method
/// channel. These tests hold its answers open and release them in the order
/// that makes an older request win.
const _channel = MethodChannel('com.flutterplaza.no_screenshot_methods');

/// One platform call the controller is waiting on.
final class _Call {
  _Call(this.method);

  final String method;
  final Completer<bool> result = Completer<bool>();
}

/// Ordering guarantees of [ScreenCaptureProtection].
///
/// The OS capture flag is process-wide and every platform call sets it
/// absolutely, so two calls in flight at once can land out of order and leave
/// the flag at the value an older request asked for. A secret screen that was
/// told it may show its words would then be unprotected. Each test below
/// answers the plugin newest call first — the worst possible order — and
/// requires the flag to end up where the state that was requested last says it
/// belongs.
///
/// The flag is modelled here rather than inferred from the calls the
/// controller made: a call that has been *asked for* has not taken effect yet,
/// so only the answer decides what the OS holds.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final controller = ScreenCaptureProtection.instance;
  final calls = <_Call>[];
  var holdsAnswers = false;
  Object answer = true;
  var protected = false;

  /// Records what answering [method] with [value] leaves the flag at, and
  /// returns the value the plugin reports.
  bool apply(String method, bool value) {
    if (method == 'screenshotOff') {
      if (value) protected = true;
    } else {
      protected = false;
    }
    return value;
  }

  /// Answers every call the controller has in flight, newest first.
  Future<void> answerNewestFirst() async {
    while (calls.isNotEmpty) {
      final call = calls.removeLast();
      if (answer case final Exception failure) {
        call.result.completeError(failure);
      } else {
        call.result.complete(apply(call.method, answer == true));
      }
      await pumpEventQueue();
    }
  }

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          if (!holdsAnswers) {
            if (call.method != 'screenshotOff') return apply(call.method, true);
            if (answer case final Exception failure) throw failure;
            return apply(call.method, answer == true);
          }
          final pending = _Call(call.method);
          calls.add(pending);
          return pending.result.future;
        });

    answer = true;
    holdsAnswers = false;
    calls.clear();

    /// The controller is a process-wide singleton, so normalise it to a known
    /// baseline before each test: preference on, no screens acquired.
    /// release() is clamped at zero, so over-releasing is a safe way to drain
    /// the count.
    for (var i = 0; i < 100; i++) {
      await controller.release();
    }
    controller.enabledByUser = true;
    await pumpEventQueue();
    protected = false;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test(
    'a release in flight cannot clear the flag a later acquire relies on',
    () async {
      await controller.acquire();
      expect(protected, isTrue);

      holdsAnswers = true;

      /// A pushed route mounts before the popped one disposes, so handing a
      /// screen back and protecting the next one overlap.
      final released = controller.release();
      final acquired = controller.acquire();
      await pumpEventQueue();

      await answerNewestFirst();

      expect(
        await acquired.timeout(const Duration(seconds: 5)),
        isTrue,
        reason: 'the second screen must be allowed to draw its secret',
      );
      await released.timeout(const Duration(seconds: 5));

      expect(
        protected,
        isTrue,
        reason: 'the flag must still be set once every request settled',
      );
    },
  );

  test('preference synchronization cannot undo a later acquire', () async {
    holdsAnswers = true;

    final synced = controller.setEnabledByUser(true);
    final acquired = controller.acquire();
    await pumpEventQueue();

    expect(calls.map((call) => call.method), ['screenshotOn', 'screenshotOff']);
    await answerNewestFirst();

    expect(await acquired, isTrue);
    expect(await synced, isTrue);
    expect(protected, isTrue);
    expect(controller.permitsSecret, isTrue);
  });

  test(
    'an opt-out in flight cannot clear the flag after opting back in',
    () async {
      await controller.acquire();
      expect(protected, isTrue);

      holdsAnswers = true;

      controller.enabledByUser = false;
      await pumpEventQueue();
      controller.enabledByUser = true;
      await pumpEventQueue();

      await answerNewestFirst();

      expect(controller.enabledByUser, isTrue);
      expect(
        protected,
        isTrue,
        reason: 'the last preference asked for protection',
      );
    },
  );

  test(
    'a platform error does not stop later requests from being applied',
    () async {
      answer = false;
      expect(await controller.acquire(), isFalse);
      expect(protected, isFalse);

      answer = PlatformException(code: 'no-window');
      expect(await controller.acquire(), isFalse);

      answer = true;
      controller.enabledByUser = false;
      await pumpEventQueue();
      expect(protected, isFalse);

      controller.enabledByUser = true;
      await pumpEventQueue();
      expect(protected, isTrue);
    },
  );
}
