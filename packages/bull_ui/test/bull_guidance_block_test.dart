import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows a 52 dp decorative box and one semantic heading', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const BullGuidanceBlock(
          icon: Icons.shield_outlined,
          title: 'Have a backup?',
          message: 'Keep it somewhere safe.',
        ),
      ),
    );
    final box = find.byType(BullIconBox);
    final title = find.text('Have a backup?');
    final message = find.text('Keep it somewhere safe.');
    expect(tester.getSize(box), const Size.square(52));
    expect(
      tester.getTopLeft(title).dy - tester.getBottomLeft(box).dy,
      BullSpacing.md,
    );
    expect(
      tester.getTopLeft(message).dy - tester.getBottomLeft(title).dy,
      BullSpacing.xxs,
    );
    final headings = tester.semantics.simulatedAccessibilityTraversal().where(
      (node) => node.label == 'Have a backup?',
    );
    expect(headings, hasLength(1));
    expect(
      headings.single,
      matchesSemantics(label: 'Have a backup?', isHeader: true),
    );
    expect(
      tester.getSemantics(message),
      matchesSemantics(label: 'Keep it somewhere safe.'),
    );
  });
}
