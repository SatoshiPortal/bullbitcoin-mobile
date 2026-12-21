import 'package:bip85/generated/l10n/bip85_localizations.dart';
import 'package:bip85/src/bip85_derivation_widget.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullDetailsTable, BullInputText, BullListRow, BullTextLink;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show Ok;
import 'package:screen_privacy/screen_privacy.dart';
import 'package:secrets/bip85.dart';

const _channel = MethodChannel('com.flutterplaza.no_screenshot_methods');

class _FakeDerivation extends Fake implements Bip85Derivation {
  _FakeDerivation({
    required this.status,
    this.alias,
    this.application = Bip85Application.bip39,
    this.index = 0,
    this.path = "m/83696968'/39'/0'/12'/0'",
  });

  @override
  final Bip85Status status;

  @override
  final String path;

  @override
  final Bip85Application application;

  @override
  final String? alias;

  @override
  final int index;
}

void main() {
  const fakeEntropy = 'fixture-not-a-real-secret-value';
  final controller = ScreenCaptureProtection.instance;
  var privacyAllowed = true;

  setUp(() async {
    privacyAllowed = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          if (call.method != 'screenshotOff') return true;
          return privacyAllowed;
        });
    for (var i = 0; i < 100; i++) {
      await controller.release();
    }
    controller.enabledByUser = true;
    await pumpEventQueue();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  Widget wrap(Widget child) => MaterialApp(
    theme: AppTheme.themeData(AppThemeType.light),
    localizationsDelegates: [
      Bip85Localizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: Bip85Localizations.supportedLocales,
    home: Scaffold(body: child),
  );

  Future<void> disposeTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  testWidgets(
    'simplified row shows alias or path, badge, and gated long-press',
    (tester) async {
      await tester.pumpWidget(
        wrap(
          Bip85DerivationWidget(
            derivation: _FakeDerivation(
              status: Bip85Status.active,
              alias: 'Coldcard child',
              application: Bip85Application.hex,
              index: 3,
              path: "128169'/16'/3'",
            ),
            entropy: fakeEntropy,
            canCopy: () => false,
          ),
        ),
      );

      expect(find.byType(BullListRow), findsOneWidget);
      expect(find.text('Coldcard child'), findsOneWidget);
      expect(find.text("HEX · 128169'/16'/3'"), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Details'), findsOneWidget);
      expect(find.text(fakeEntropy), findsNothing);
      expect(find.bySemanticsLabel(fakeEntropy), findsNothing);

      final gatedLink = tester.widget<BullTextLink>(find.byType(BullTextLink));
      expect(gatedLink.onLongPress, isNull);
      expect(gatedLink.copyValue, "128169'/16'/3'");

      await tester.pumpWidget(
        wrap(
          Bip85DerivationWidget(
            derivation: _FakeDerivation(status: Bip85Status.active),
            entropy: fakeEntropy,
            canCopy: () => true,
          ),
        ),
      );

      expect(find.text("m/83696968'/39'/0'/12'/0'"), findsOneWidget);
      expect(find.text('BIP39 · #0'), findsOneWidget);
      final copyLink = tester.widget<BullTextLink>(find.byType(BullTextLink));
      expect(copyLink.onLongPress, isNull);
      expect(copyLink.copyValue, "m/83696968'/39'/0'/12'/0'");

      await disposeTree(tester);
    },
  );

  testWidgets(
    'active detail sheet excludes entropy from semantics, resets on reopen, '
    'edits alias, and confirms revoke',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        String? savedAlias;
        var revokedCount = 0;

        await tester.pumpWidget(
          wrap(
            Bip85DerivationWidget(
              derivation: _FakeDerivation(status: Bip85Status.active, index: 2),
              entropy: fakeEntropy,
              canCopy: () => false,
              onAliasChanged: (_, alias) async {
                savedAlias = alias;
                return const Ok(null);
              },
              onDerivationRevoked: (_) async => revokedCount++,
            ),
          ),
        );

        await tester.tap(find.text('Details'));
        await tester.pumpAndSettle();

        expect(find.byType(BullDetailsTable), findsOneWidget);
        expect(find.text('Derivation details'), findsOneWidget);
        expect(find.text('None'), findsOneWidget);
        expect(find.text('BIP39'), findsOneWidget);
        expect(find.text('#2'), findsOneWidget);
        expect(find.text('••••••••••••'), findsOneWidget);
        expect(find.text(fakeEntropy), findsNothing);
        expect(find.bySemanticsLabel(fakeEntropy), findsNothing);

        // Copy button is disabled when canCopy returns false.
        expect(
          tester.getSemantics(find.bySemanticsLabel('Copy derived entropy')),
          isSemantics(isButton: true, isEnabled: false),
        );

        // Reveal entropy and verify it still never enters the semantics tree.
        await tester.tap(find.byTooltip('Show derived entropy'));
        await tester.pump();
        expect(find.text(fakeEntropy), findsOneWidget);
        expect(find.byTooltip('Hide derived entropy'), findsOneWidget);
        expect(find.bySemanticsLabel(fakeEntropy), findsNothing);

        // Closing and reopening starts obscured again.
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Details'));
        await tester.pumpAndSettle();
        expect(find.text('••••••••••••'), findsOneWidget);
        expect(find.text(fakeEntropy), findsNothing);

        // Edit alias via BullInputText and save.
        await tester.tap(find.byTooltip('Edit alias'));
        await tester.pump();
        expect(find.byType(BullInputText), findsOneWidget);
        await tester.enterText(find.byType(TextField), '  Vault key  ');
        await tester.tap(find.bySemanticsLabel('Save alias'));
        await tester.pumpAndSettle();
        expect(savedAlias, 'Vault key');
        expect(find.text('Vault key'), findsWidgets);

        // Revoke goes through BullConfirmSheet; cancel leaves it intact.
        await tester.tap(find.bySemanticsLabel('Revoke'));
        await tester.pumpAndSettle();
        expect(find.text('Revoke this entry?'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Cancel'));
        await tester.pumpAndSettle();
        expect(revokedCount, 0);

        // Confirming revoke calls the callback and closes the detail sheet.
        await tester.tap(find.bySemanticsLabel('Revoke'));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Revoke').last);
        await tester.pumpAndSettle();
        expect(revokedCount, 1);
        expect(find.byType(BullDetailsTable), findsNothing);

        await disposeTree(tester);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('revoked derivation hides entropy and supports reactivation', (
    tester,
  ) async {
    var activatedCount = 0;

    await tester.pumpWidget(
      wrap(
        Bip85DerivationWidget(
          derivation: _FakeDerivation(status: Bip85Status.revoked),
          entropy: fakeEntropy,
          canCopy: () => true,
          onDerivationActivated: (_) async => activatedCount++,
        ),
      ),
    );

    expect(find.text('Revoked'), findsOneWidget);
    final link = tester.widget<BullTextLink>(find.byType(BullTextLink));
    expect(link.onLongPress, isNull);
    expect(link.copyValue, "m/83696968'/39'/0'/12'/0'");

    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Show derived entropy'), findsNothing);
    expect(find.byTooltip('Edit alias'), findsNothing);
    expect(find.bySemanticsLabel('Copy derived entropy'), findsNothing);
    expect(find.text(fakeEntropy), findsNothing);

    await tester.tap(find.bySemanticsLabel('Reactivate'));
    await tester.pumpAndSettle();
    expect(activatedCount, 1);
    expect(find.byType(BullDetailsTable), findsNothing);

    await disposeTree(tester);
  });

  testWidgets('detail sheet stays hidden when screen privacy is unavailable', (
    tester,
  ) async {
    privacyAllowed = false;

    await tester.pumpWidget(
      wrap(
        Bip85DerivationWidget(
          derivation: _FakeDerivation(status: Bip85Status.active),
          entropy: fakeEntropy,
          canCopy: () => true,
        ),
      ),
    );

    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Screen protection could not be turned on, so this secret stays hidden.',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Retry'), findsOneWidget);
    expect(find.byType(BullDetailsTable), findsNothing);
    expect(find.text('••••••••••••'), findsNothing);
    expect(find.text(fakeEntropy), findsNothing);

    await disposeTree(tester);
  });
}
