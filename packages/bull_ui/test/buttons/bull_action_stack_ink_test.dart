import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Color? fill(WidgetTester tester, String label) {
    final scope = find.widgetWithText(BullButton, label.toUpperCase());
    final container = tester.widget<Container>(
      find.descendant(of: scope, matching: find.byType(Container)).first,
    );
    return (container.decoration as BoxDecoration?)?.color;
  }

  Future<void> pump(WidgetTester tester, {required bool ink}) =>
      tester.pumpWidget(
        wrapWithTheme(
          BullActionStack(
            ink: ink,
            primary: BullStackAction(label: 'Copy address', onPressed: () {}),
            secondary: [
              BullStackAction(label: 'Copy amount', onPressed: () {}),
            ],
          ),
        ),
      );

  testWidgets('the filled action is red by default', (tester) async {
    await pump(tester, ink: false);
    expect(fill(tester, 'Copy address'), testBullTheme.primary);
  });

  testWidgets('ink fills it black; the others stay outlined', (tester) async {
    await pump(tester, ink: true);
    expect(fill(tester, 'Copy address'), testBullTheme.actionButton);
    expect(fill(tester, 'Copy amount'), isNot(testBullTheme.actionButton));
  });
}
