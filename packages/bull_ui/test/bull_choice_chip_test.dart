import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('an uppercase choice, filled once selected, in a 48 dp target', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final picked = <String>[];
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          home: Scaffold(
            body: Row(
              children: [
                BullChoiceChip(
                  label: 'All',
                  selected: true,
                  onSelected: () => picked.add('All'),
                ),
                BullChoiceChip(
                  label: 'Canada',
                  selected: false,
                  onSelected: () => picked.add('Canada'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('ALL'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('All')),
        isSemantics(
          label: 'All',
          isButton: true,
          hasSelectedState: true,
          isSelected: true,
          hasTapAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Canada')),
        isSemantics(
          label: 'Canada',
          isButton: true,
          hasSelectedState: true,
          isSelected: false,
          hasTapAction: true,
        ),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await tester.tap(find.text('CANADA'));
      expect(picked, ['Canada']);
    } finally {
      semantics.dispose();
    }
  });
}
