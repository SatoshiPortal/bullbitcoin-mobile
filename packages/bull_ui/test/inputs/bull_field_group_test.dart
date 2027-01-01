import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_app.dart';

void main() {
  testWidgets('only grouped editors share their resting outline', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        Column(
          children: [
            BullFieldGroup(
              rows: [
                BullInputText(label: 'Grouped', value: '', onChanged: (_) {}),
                const BullBorderedTile(child: Text('Grouped tile')),
              ],
            ),
            BullInputText(label: 'Standalone', value: '', onChanged: (_) {}),
          ],
        ),
      ),
    );
    final editors = find.byType(TextField);
    InputDecoration? decoration(Finder field) =>
        tester.widget<TextField>(field).decoration;
    expect(
      decoration(editors.first)?.enabledBorder?.borderSide.color,
      testBullTheme.transparent,
    );
    expect(
      decoration(editors.last)?.enabledBorder?.borderSide.color,
      testBullTheme.border,
    );
    expect(
      decoration(editors.first)?.focusedBorder?.borderSide.color,
      testBullTheme.text,
    );
    expect(
      decoration(editors.first)?.errorBorder?.borderSide.color,
      testBullTheme.error,
    );
    final divider = find.byType(Divider);
    expect(divider, findsOneWidget);
    expect(tester.getSize(divider).height, BullSizes.borderHairline);
    await tester.tap(editors.first);
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('GROUPED')).style?.color,
      testBullTheme.text,
    );
  });
}
