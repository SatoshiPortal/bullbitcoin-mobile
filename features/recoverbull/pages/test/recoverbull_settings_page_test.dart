import 'package:bull_ui/bull_ui.dart' show BullSwitch;
import 'package:recoverbull_pages/recoverbull_pages.dart'
    show
        RecoverBullLocalizations,
        RecoverBullSettingsData,
        RecoverBullSettingsPage;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('settings names its controls and submits the edited URL', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      String? saved;
      bool? monitoring;
      var openedHelp = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: [RecoverBullLocalizations.delegate],
          home: RecoverBullSettingsPage(
            data: const RecoverBullSettingsData(
              url: 'http://example.onion',
              canEdit: true,
              monitoringEnabled: true,
            ),
            onBack: () {},
            onLearnMore: () => openedHelp = true,
            onMonitoringChanged: (value) => monitoring = value,
            onSave: (value) async {
              saved = value;
              return true;
            },
          ),
        ),
      );

      final toggle = find.bySemanticsLabel('Backup monitoring');
      expect(
        tester.getSemantics(toggle),
        matchesSemantics(
          label: 'Backup monitoring',
          hasToggledState: true,
          isToggled: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      await tester.tap(find.byType(BullSwitch));
      expect(monitoring, isFalse);
      await tester.tap(find.bySemanticsLabel('Learn more about RecoverBull'));
      expect(openedHelp, isTrue);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(find.text('Edit'));
      await tester.pump();
      final input = find.byType(TextFormField);
      expect(find.bySemanticsLabel('Key Server URL'), findsWidgets);
      await tester.enterText(input, '');
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('URL is required'), findsOneWidget);
      expect(saved, isNull);
      await tester.enterText(input, ' http://preview.onion ');
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(saved, 'http://preview.onion');
      expect(input, findsNothing);
    } finally {
      semantics.dispose();
    }
  });
}
