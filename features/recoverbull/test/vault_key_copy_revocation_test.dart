import 'package:bull_recoverbull/bull_recoverbull.dart' show RecoverBullFeature;
import 'package:recoverbull_pages/recoverbull_pages.dart';
import 'package:bull_recoverbull/src/views/view_vault_key_view.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_privacy/screen_privacy.dart';
import 'package:secrets/secrets.dart';

/// The `no_screenshot` plugin flips the OS capture flag through this channel.
const _channel = MethodChannel('com.flutterplaza.no_screenshot_methods');

/// A published test fixture, never production material.
const _copiedMessage = 'Copied';

Widget _app(Widget child) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: RecoverBullFeature.localizationsDelegates,
  supportedLocales: RecoverBullLocalizations.supportedLocales,
  home: child,
);

/// The vault key is shown and copied from a screen whose capture permission can
/// be taken back. A tap is recognised on release, so a finger that went down
/// while the screen was protected can still reach the copy action after a later
/// pass took the permission away. The copy must therefore read the permission
/// at the moment of the write, not the one the screen revealed on.
///
/// The page can also stop revealing on its own: leaving the foreground drops
/// what it shows without asking the platform for anything, so the permission
/// still stands while the reveal it was built with is gone.
void main() {
  final key = VaultKey('ab' * 32);
  final controller = ScreenCaptureProtection.instance;
  final writes = <String?>[];
  var answer = true;

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          if (call.method != 'screenshotOff') return true;
          return answer;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            writes.add((call.arguments as Map)['text'] as String?);
          }
          return null;
        });
    writes.clear();
    answer = true;

    // The controller is a process-wide singleton: normalise it before a test.
    for (var i = 0; i < 100; i++) {
      await controller.release();
    }
    controller.enabledByUser = true;
    await pumpEventQueue();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  /// Mounts the page, waits for its confirmed protection and reveals the key.
  Future<void> reveal(WidgetTester tester) async {
    await tester.pumpWidget(
      _app(ViewVaultKeyView(vaultKey: key, copiedMessage: _copiedMessage)),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text(key.hex), findsNothing);
    await tester.tap(find.byType(BullButton));
    await tester.pump();
    expect(find.text(key.hex), findsOneWidget);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
  }

  testWidgets('a copy made while the screen is protected writes the key', (
    tester,
  ) async {
    await reveal(tester);
    expect(controller.permitsSecret, isTrue);

    await tester.tap(find.widgetWithText(BullInlineTextButton, 'Copy'));
    await settle(tester);

    expect(writes, [key.hex]);
    expect(find.text(_copiedMessage), findsOneWidget);

    // Let the confirmation expire before the tree goes away.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_app(const SizedBox.shrink()));
    await settle(tester);
  });

  testWidgets('a copy released after the permission is revoked writes nothing', (
    tester,
  ) async {
    await reveal(tester);
    expect(controller.permitsSecret, isTrue);

    // The finger goes down while the screen is still protected. The tap is
    // recognised on release, so the copy starts after the touch.
    final down = await tester.startGesture(
      tester.getCenter(find.widgetWithText(BullInlineTextButton, 'Copy')),
    );

    // A later pass reports that capture is no longer blocked. The gate is told
    // when the change reaches it, which is after this pass settles; the frame
    // that would hide the key is deferred until the finger is up.
    answer = false;
    expect(await controller.resync(), isFalse);
    expect(controller.permitsSecret, isFalse);

    await down.up();
    await settle(tester);

    final written = List<String?>.of(writes);
    final claimedSuccess = find.text(_copiedMessage).evaluate().isNotEmpty;
    expect(
      written,
      isEmpty,
      reason: 'an unprotected screen must not write its vault key',
    );
    expect(
      claimedSuccess,
      isFalse,
      reason: 'a copy that was not made must not claim success',
    );

    await tester.pumpWidget(_app(const SizedBox.shrink()));
    await settle(tester);
  });

  testWidgets('a copy released after the page stops revealing writes nothing', (
    tester,
  ) async {
    await reveal(tester);
    expect(controller.permitsSecret, isTrue);

    // The finger goes down while the copy action is still on screen.
    final down = await tester.startGesture(
      tester.getCenter(find.widgetWithText(BullInlineTextButton, 'Copy')),
    );

    // The app goes inactive. The page stops revealing at once and asks the
    // platform for nothing, so the permission it was granted still stands while
    // the frame that would hide the copy action is deferred until the finger is
    // up. The release therefore reaches the action after the page itself
    // stopped showing the key.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(
      controller.permitsSecret,
      isTrue,
      reason: 'leaving the foreground asks the platform for nothing',
    );
    expect(
      find.widgetWithText(BullInlineTextButton, 'Copy'),
      findsOneWidget,
      reason: 'no frame has hidden the copy action the finger is on',
    );

    await down.up();
    await settle(tester);

    final written = List<String?>.of(writes);
    final claimedSuccess = find.text(_copiedMessage).evaluate().isNotEmpty;

    // Restore the lifecycle before asserting, so no failure leaks it.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    await tester.pumpWidget(_app(const SizedBox.shrink()));
    await settle(tester);

    expect(
      written,
      isEmpty,
      reason: 'a page that stopped revealing must not copy its vault key',
    );
    expect(
      claimedSuccess,
      isFalse,
      reason: 'a copy that was not made must not claim success',
    );
  });
}
