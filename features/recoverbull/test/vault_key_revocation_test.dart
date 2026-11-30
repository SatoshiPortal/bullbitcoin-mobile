import 'dart:async';

import 'package:bull_recoverbull/bull_recoverbull.dart' show RecoverBullFeature;
import 'package:bull_recoverbull/generated/l10n/recoverbull_localizations.dart';
import 'package:bull_recoverbull/src/ui/screens/view_vault_key_page.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_privacy/screen_privacy.dart';
import 'package:secrets/secrets.dart';

/// The `no_screenshot` plugin flips the OS capture flag through this method
/// channel. These tests hold its answers open so they can land an older clear
/// after a newer block, then refuse the correction that follows.
const _channel = MethodChannel('com.flutterplaza.no_screenshot_methods');

Widget _app(Widget child) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: RecoverBullFeature.localizationsDelegates,
  supportedLocales: RecoverBullLocalizations.supportedLocales,
  home: child,
);

/// One platform call the plugin has not answered yet.
final class _Call {
  _Call(this.method);

  final String method;
  final Completer<bool> result = Completer<bool>();
}

/// A mounted secret screen keeps showing its words only while capture blocking
/// is in effect. The OS flag is absolute and the plugin's answers can arrive in
/// any order, so a screen that was told it may reveal can be unprotected again
/// by a call that was issued for an older state. When the correction that
/// follows is refused or throws, the correction is the last word: the words
/// must go back behind the gate, and only a later confirmed call may reveal
/// them again.
void main() {
  final key = VaultKey('ab' * 32);
  final controller = ScreenCaptureProtection.instance;

  final calls = <_Call>[];
  var holdsAnswers = false;
  Object answer = true;
  var protected = false;

  /// Records what answering [method] with [value] leaves the OS flag at, and
  /// returns the value the plugin reports.
  bool apply(String method, bool value) {
    if (method == 'screenshotOff') {
      if (value) protected = true;
    } else {
      protected = false;
    }
    return value;
  }

  Future<bool> answerNow(String method) async {
    if (method != 'screenshotOff') return apply(method, true);
    if (answer case final Exception failure) throw failure;
    return apply(method, answer == true);
  }

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) {
          if (!holdsAnswers) return answerNow(call.method);
          final pending = _Call(call.method);
          calls.add(pending);
          return pending.result.future;
        });

    calls.clear();
    holdsAnswers = false;
    answer = true;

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

  /// Runs the frames and microtasks a settled platform call needs to reach the
  /// widgets: the future and the permission both rebuild the gate.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
  }

  /// Mounts the page, waits for its confirmed protection and reveals the key.
  Future<void> reveal(WidgetTester tester) async {
    await tester.pumpWidget(
      _app(ViewVaultKeyPage(vaultKey: key, copiedMessage: 'Copied')),
    );
    await tester.pump();
    expect(protected, isTrue, reason: 'the screen must be protected first');
    expect(find.text(key.hex), findsNothing);

    await tester.tap(find.byType(BullButton));
    await tester.pump();
    expect(find.text(key.hex), findsOneWidget);
  }

  /// Hands one screen back while another takes protection, lets the older
  /// clear land last, and answers the correction with [outcome].
  Future<void> revoke(WidgetTester tester, String outcome) async {
    holdsAnswers = true;
    final released = controller.release();
    final acquired = controller.acquire();
    await tester.pump();
    expect(calls.map((call) => call.method), [
      'screenshotOn',
      'screenshotOff',
    ], reason: 'the release and the acquisition each issued one call');

    // The newer call lands first: capture is blocked again, so the screen that
    // acquired it may reveal.
    calls[1].result.complete(apply(calls[1].method, true));
    await tester.pump();
    expect(await acquired, isTrue);
    expect(find.text(key.hex), findsOneWidget);

    // The older clear lands afterwards and unblocks capture on the mounted
    // screen. The pass that issued it notices the state moved on and issues a
    // correction.
    calls[0].result.complete(apply(calls[0].method, true));
    await tester.pump();
    expect(calls.map((call) => call.method), [
      'screenshotOn',
      'screenshotOff',
      'screenshotOff',
    ], reason: 'the stale pass issues a correction for the current state');
    expect(protected, isFalse);

    if (outcome == 'refused') {
      calls[2].result.complete(apply(calls[2].method, false));
    } else {
      calls[2].result.completeError(PlatformException(code: 'unavailable'));
    }
    await tester.pump();
    await released.timeout(const Duration(seconds: 5));
    await tester.pump();

    expect(
      protected,
      isFalse,
      reason: 'the correction could not block capture',
    );
  }

  for (final outcome in ['refused', 'throws']) {
    testWidgets('a correction that is $outcome hides the vault key again', (
      tester,
    ) async {
      await reveal(tester);
      await revoke(tester, outcome);

      expect(
        find.text(key.hex),
        findsNothing,
        reason: 'an unprotected screen must not keep showing its words',
      );
      expect(find.widgetWithText(BullButton, 'Vault key'), findsNothing);
      expect(find.widgetWithText(BullButton, 'Retry'), findsOneWidget);

      holdsAnswers = false;
      await tester.pumpWidget(_app(const SizedBox.shrink()));
      await tester.pump();
    });
  }

  testWidgets('a retry reveals the vault key only once capture is blocked '
      'again', (tester) async {
    await reveal(tester);
    await revoke(tester, 'refused');
    holdsAnswers = false;

    answer = false;
    await tester.tap(find.widgetWithText(BullButton, 'Retry'));
    await settle(tester);
    expect(
      find.text(key.hex),
      findsNothing,
      reason: 'a refused retry is no permission to reveal',
    );
    expect(find.widgetWithText(BullButton, 'Retry'), findsOneWidget);

    answer = true;
    await tester.tap(find.widgetWithText(BullButton, 'Retry'));
    await settle(tester);
    expect(protected, isTrue);
    expect(find.text(key.hex), findsOneWidget);
    expect(find.widgetWithText(BullButton, 'Retry'), findsNothing);

    await tester.pumpWidget(_app(const SizedBox.shrink()));
    await tester.pump();
  });
}
