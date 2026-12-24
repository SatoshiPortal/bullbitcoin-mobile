import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show SettingsExperimentalFeatureRow;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the body and switch have independent named 48dp actions', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var enabled = true;
    var opened = 0;
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, setState) => SettingsExperimentalFeatureRow(
                icon: Icons.account_balance_wallet_outlined,
                title: 'Ark',
                openLabel: 'Open Ark',
                enabled: enabled,
                onOpen: () => opened++,
                onChanged: (value) => setState(() => enabled = value),
              ),
            ),
          ),
        ),
      );
      final open = find.bySemanticsLabel('Open Ark');
      final switchControl = find.byType(Switch);
      expect(
        tester.getSemantics(open),
        isSemantics(label: 'Open Ark', isButton: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(switchControl),
        isSemantics(label: 'Ark', hasToggledState: true, isToggled: true),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(open);
      expect(opened, 1);
      await tester.tap(switchControl);
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(open, findsNothing);
      expect(
        tester.getSemantics(switchControl),
        isSemantics(label: 'Ark', hasToggledState: true, isToggled: false),
      );
      await tester.tap(find.text('Ark'));
      expect(opened, 1);
    } finally {
      semantics.dispose();
    }
  });
}
