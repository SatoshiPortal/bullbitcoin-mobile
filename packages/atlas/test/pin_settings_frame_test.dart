import 'dart:math';

import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullPinDots, SettingsListPage;
import 'package:access_pages/access_pages.dart'
    show PinEntryPage, PinSettingsPage;
import 'package:settings_pages/settings_pages.dart' show SettingsHubPage;
import 'package:bull_ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('PIN settings confirms an entry inside the settings router', (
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
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          home: Scaffold(body: build(settings)),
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
      expect(find.text('Create new pin'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BullPinDots),
          matching: find.bySemanticsLabel('Create new pin'),
        ),
        findsOneWidget,
      );

      // Use actual keypad positions, generated at runtime. Neither the entered
      // value nor individual keys are used as assertion labels.
      final keys = find.bySemanticsLabel(RegExp(r'^\d$'));
      final keyCount = keys.evaluate().length;
      expect(
        keyCount == 10,
        isTrue,
        reason: 'Only keypad keys have digit labels.',
      );
      final random = Random();
      final taps = <Offset>[];
      final entry = find.byType(PinEntryPage);
      while (tester.widget<PinEntryPage>(entry).onSubmit == null) {
        if (taps.length == keyCount) {
          fail('Choosing never enabled submission');
        }
        final position = tester.getCenter(keys.at(random.nextInt(keyCount)));
        taps.add(position);
        await tester.tapAt(position);
        await tester.pumpAndSettle();
      }
      await tap('CONTINUE');
      expect(find.text('Confirm new pin'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BullPinDots),
          matching: find.bySemanticsLabel('Confirm new pin'),
        ),
        findsOneWidget,
      );
      expect(location(), '/settings/pin-code');
      expect(tester.widget<PinEntryPage>(entry).onSubmit, isNull);

      for (final position in taps) {
        await tester.tapAt(position);
        await tester.pumpAndSettle();
      }
      await tap('CONFIRM');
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
