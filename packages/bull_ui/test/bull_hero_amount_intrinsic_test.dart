import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Limit order price: the hero sits in a BullScrollableColumn, whose
  // IntrinsicHeight used to hit the field's LayoutBuilder and crash.
  for (final tappable in [false, true]) {
    testWidgets('a hero amount${tappable ? ' with a tappable code' : ''} '
        'lives in a scrollable column', (tester) async {
      final controller = TextEditingController(text: '57295');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        wrapWithTheme(
          BullScrollableColumn(
            children: [
              BullAmountInput.quoted(
                amountController: controller,
                code: 'CAD',
                decimals: 2,
                onCodeTap: tappable ? () {} : null,
                codeTooltip: tappable ? 'Choose a currency' : null,
              ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(EditableText), findsOneWidget);
    });
  }
}
