import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a suggestion is a named 48 dp chip that fills the field', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var picked = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        BullSuggestionChip(label: 'Rent October', onPressed: () => picked++),
      ),
    );
    expect(find.text('Rent October'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Rent October'));
    expect(picked, 1);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
