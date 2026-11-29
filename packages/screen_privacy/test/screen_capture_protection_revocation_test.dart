import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screen_privacy/screen_privacy.dart';

/// The `no_screenshot` plugin flips the OS capture flag through this method
/// channel. These tests hold its answers open and release them in the order
/// that lets an older request win.
const _channel = MethodChannel('com.flutterplaza.no_screenshot_methods');

/// One platform call the controller is waiting on.
final class _Call {
  _Call(this.method);

  final String method;
  final Completer<bool> result = Completer<bool>();
}

/// A failed correction must revoke the permission it was issued for.
///
/// Every platform call sets the capture flag absolutely, so a call issued for
/// an older state can land after a newer one and leave a mounted secret screen
/// unprotected. The pass that issued the stale call repairs the flag, but the
/// repair is another native call: the platform can refuse it or throw. The
/// verdict of that repair cannot be delivered through the `Future<bool>` an
/// earlier acquisition already completed, so the controller publishes the
/// permission as it settles, and a screen that was told it may reveal hides its
/// secret when a later outcome takes that permission back. Only a later call
/// that is confirmed may grant it again.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final controller = ScreenCaptureProtection.instance;
  final calls = <_Call>[];
  var holdsAnswers = false;
  Object answer = true;
  var protected = false;
  final permissions = <bool>[];
  StreamSubscription<bool>? subscription;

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
    permissions.clear();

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

    subscription = controller.permissionChanges.listen(permissions.add);
  });

  tearDown(() async {
    await subscription?.cancel();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  /// Hands one screen back while another takes protection, lets the older
  /// clear land last, and answers the correction with [outcome].
  Future<void> revoke(String outcome) async {
    expect(await controller.acquire(), isTrue);
    expect(controller.permitsSecret, isTrue);
    expect(protected, isTrue);

    holdsAnswers = true;

    /// A pushed route mounts before the popped one disposes, so handing a
    /// screen back and protecting the next one overlap.
    final released = controller.release();
    final acquired = controller.acquire();
    await pumpEventQueue();
    expect(calls.map((call) => call.method), [
      'screenshotOn',
      'screenshotOff',
    ], reason: 'the release and the acquisition each issued one call');

    // The newer call lands first: capture is blocked again, so the screen that
    // acquired it may reveal.
    calls[1].result.complete(apply(calls[1].method, true));
    await pumpEventQueue();
    expect(await acquired, isTrue);
    expect(controller.permitsSecret, isTrue);

    // The older clear lands afterwards and unblocks capture. The pass that
    // issued it repairs the flag for the state that is wanted now.
    calls[0].result.complete(apply(calls[0].method, true));
    await pumpEventQueue();
    expect(calls.map((call) => call.method), [
      'screenshotOn',
      'screenshotOff',
      'screenshotOff',
    ], reason: 'the stale pass issues a correction for the current state');
    expect(protected, isFalse);

    switch (outcome) {
      case 'refused':
        calls[2].result.complete(apply(calls[2].method, false));
      case 'throws':
        calls[2].result.completeError(PlatformException(code: 'unavailable'));
    }
    await released.timeout(const Duration(seconds: 5));
    await pumpEventQueue();
    holdsAnswers = false;
    expect(
      protected,
      isFalse,
      reason: 'the correction could not block capture',
    );
  }

  for (final outcome in ['refused', 'throws']) {
    test(
      'a correction that is $outcome revokes the granted permission',
      () async {
        await revoke(outcome);

        expect(
          controller.permitsSecret,
          isFalse,
          reason: 'a mounted screen must not keep a permission the flag lost',
        );
        expect(
          permissions.last,
          isFalse,
          reason: 'screens watching the permission are told to hide',
        );
      },
    );
  }

  test(
    'a later resync grants the permission again only once it is confirmed',
    () async {
      await revoke('refused');

      answer = false;
      expect(await controller.resync(), isFalse);
      expect(
        controller.permitsSecret,
        isFalse,
        reason: 'a refused resync is no permission to reveal',
      );

      holdsAnswers = true;
      final pending = controller.resync();
      await pumpEventQueue();
      expect(calls.last.method, 'screenshotOff');
      expect(
        controller.permitsSecret,
        isFalse,
        reason: 'nothing is confirmed while the correction is in flight',
      );

      calls.last.result.complete(apply(calls.last.method, true));
      holdsAnswers = false;
      expect(await pending, isTrue);
      await pumpEventQueue();
      expect(controller.permitsSecret, isTrue);
      expect(permissions.last, isTrue);
    },
  );

  test('a successful correction keeps the permission granted', () async {
    expect(await controller.acquire(), isTrue);
    holdsAnswers = true;

    final released = controller.release();
    final acquired = controller.acquire();
    await pumpEventQueue();

    calls[1].result.complete(apply(calls[1].method, true));
    await pumpEventQueue();
    expect(await acquired, isTrue);

    calls[0].result.complete(apply(calls[0].method, true));
    await pumpEventQueue();
    calls[2].result.complete(apply(calls[2].method, true));
    await released.timeout(const Duration(seconds: 5));
    await pumpEventQueue();

    expect(protected, isTrue);
    expect(controller.permitsSecret, isTrue);
  });
}
