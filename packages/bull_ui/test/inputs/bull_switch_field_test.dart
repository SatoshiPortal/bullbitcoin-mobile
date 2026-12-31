import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'a boxed form switch is named, centred and toggles from either end',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        var value = false;
        var enabled = true;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(AppThemeType.light),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 350,
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      rebuild = setState;
                      return BullSwitchField(
                        label: 'Corporate account',
                        value: value,
                        onChanged: enabled
                            ? (next) => setState(() => value = next)
                            : null,
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        final field = find.byType(BullSwitchField);
        final title = find.text('Corporate account');
        final toggle = find.bySemanticsLabel('Corporate account');
        expect(tester.getSize(field).height, BullSizes.input);
        expect(tester.getCenter(title).dy, tester.getCenter(field).dy);
        expect(
          tester.getCenter(find.byType(BullSwitch)).dy,
          tester.getCenter(field).dy,
        );
        expect(toggle, findsOneWidget);
        expect(
          tester.getSemantics(toggle),
          isSemantics(
            label: 'Corporate account',
            hasToggledState: true,
            isToggled: false,
          ),
        );
        await tester.tap(title);
        await tester.pumpAndSettle();
        expect(
          tester.getSemantics(toggle),
          isSemantics(
            label: 'Corporate account',
            hasToggledState: true,
            isToggled: true,
          ),
        );
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(value, isFalse);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        rebuild(() => enabled = false);
        await tester.pumpAndSettle();
        expect(
          tester.getSemantics(toggle).flagsCollection.isEnabled.toBoolOrNull(),
          isFalse,
        );
        await tester.tap(title);
        expect(value, isFalse);
      } finally {
        semantics.dispose();
      }
    },
  );
}
