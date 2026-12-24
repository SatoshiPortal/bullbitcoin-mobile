import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullPinDots, SettingsListPage;
import 'package:access_pages/access_pages.dart'
    show AccessLocalizations, PinEntryPage, PinEntryStep, PinSettingsPage;
import 'package:settings_pages/settings_pages.dart' show SettingsHubPage;
import 'package:bull_ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('PIN settings previews entry states inside the settings router', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final settings = atlasEntryById('settings-hub');
      final build = atlasPageFrames['settings-hub'];
      if (settings == null || build == null) fail('Settings hub is not framed');
      const fixture = 'start-pin-settings';
      var variant = 'unset';
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => AtlasFixtureSelection(
                values: {fixture: variant},
                onSelected: (id, value) {
                  expect(id, fixture);
                  setState(() => variant = value);
                },
                child: build(settings),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final hub = find.byType(SettingsHubPage);
      final router = GoRouter.of(tester.element(hub));
      String location() =>
          router.routerDelegate.currentConfiguration.last.matchedLocation;

      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await tap('App');
      expect(location(), AtlasLink.locationOf('settings-app'));
      await tap('Security PIN');
      expect(find.byType(PinSettingsPage), findsOneWidget);
      expect(location(), '/settings/pin-code');
      expect(
        GoRouter.of(tester.element(find.byType(PinSettingsPage))),
        same(router),
      );
      await tap('CREATE PIN');
      final entry = find.byType(PinEntryPage);
      final copy = AccessLocalizations.of(tester.element(entry));
      expect(find.text(copy.pinCodeCreateDescription), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BullPinDots),
          matching: find.bySemanticsLabel(copy.pinCodeCreateTitle),
        ),
        findsOneWidget,
      );

      expect(tester.widget<PinEntryPage>(entry).step, PinEntryStep.choose);
      await tap('CONTINUE');
      expect(tester.widget<PinEntryPage>(entry).step, PinEntryStep.confirm);
      expect(
        find.descendant(
          of: find.byType(BullPinDots),
          matching: find.bySemanticsLabel(copy.pinCodeConfirmTitle),
        ),
        findsOneWidget,
      );
      expect(location(), '/settings/pin-code');
      AtlasFixtureVariants.select(tester.element(entry), fixture, 'mismatch');
      await tester.pumpAndSettle();
      expect(find.text(copy.pinCodeMismatchError), findsOneWidget);
      await tap('CONFIRM');
      expect(location(), '/settings/pin-code');
      expect(find.byType(PinSettingsPage), findsOneWidget);
      expect(find.bySemanticsLabel(copy.pinCodeChangeButton), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(location(), AtlasLink.locationOf('settings-app'));
      expect(find.byType(SettingsListPage), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(location(), '/settings');
      expect(hub, findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
}
