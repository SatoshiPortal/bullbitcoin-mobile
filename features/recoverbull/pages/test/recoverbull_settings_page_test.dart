import 'package:bull_ui/bull_ui.dart'
    show BullCopyField, BullSwitch, BullSwitchField, BullUiLocalizations;
import 'package:recoverbull_pages/recoverbull_pages.dart'
    show
        RecoverBullLocalizations,
        RecoverBullSettingsData,
        RecoverBullSettingsPage;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a non-editable server remains copyable', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: [
          RecoverBullLocalizations.delegate,
          BullUiLocalizations.delegate,
        ],
        home: RecoverBullSettingsPage(
          data: const RecoverBullSettingsData(
            url: 'http://example.onion',
            canEdit: false,
          ),
          onBack: () {},
          onLearnMore: () {},
          onSave: (_) async => true,
        ),
      ),
    );
    expect(find.byType(BullCopyField), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
  });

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
          localizationsDelegates: [
            RecoverBullLocalizations.delegate,
            BullUiLocalizations.delegate,
          ],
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

      expect(find.text('KEY SERVER URL'), findsOneWidget);
      expect(find.byType(BullSwitchField), findsOneWidget);
      expect(find.byIcon(Icons.visibility_outlined), findsNothing);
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
      expect(find.text('EDIT'), findsNothing);
      final input = find.byType(TextFormField);
      expect(find.text('KEY SERVER URL'), findsOneWidget);
      expect(find.bySemanticsLabel('Key Server URL'), findsWidgets);
      final labelRect = tester.getRect(find.text('KEY SERVER URL'));
      final inputRect = tester.getRect(input);
      expect(labelRect.top, greaterThanOrEqualTo(inputRect.top));
      expect(labelRect.bottom, lessThan(inputRect.bottom));
      await tester.enterText(input, '');
      await tester.pump();
      expect(find.text('URL is required'), findsOneWidget);
      final save = find.text('SAVE');
      expect(save, findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Save')),
        isSemantics(isButton: true, isEnabled: false),
      );
      expect(saved, isNull);
      await tester.enterText(input, ' http://preview.onion ');
      await tester.pump();
      await tester.tap(find.text('SAVE'));
      await tester.pump();
      expect(saved, 'http://preview.onion');
      expect(
        tester.widget<TextFormField>(input).controller?.text,
        'http://preview.onion',
      );
    } finally {
      semantics.dispose();
    }
  });
}
