import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // App-wide notices are mounted in MaterialApp.builder, where no route provides a Material.
  testWidgets('works above the navigator, without a Material ancestor', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        builder: (context, child) => Stack(
          children: [
            ?child,
            Align(
              alignment: Alignment.bottomCenter,
              child: BullButton.small(
                label: 'Notice',
                onPressed: () => taps++,
                bgColor: context.bull.primary,
                textColor: context.bull.onPrimary,
              ),
            ),
          ],
        ),
        home: const SizedBox.shrink(),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Notice'));
    expect(taps, 1);
  });

  // The tooltip repeats the label that is already on the button, so a screen
  // reader used to announce the label and then the tooltip: the same words
  // twice. The visible text names the button; the bubble stays visual only.
  testWidgets('names itself once, without a tooltip in the semantics tree', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        home: Scaffold(
          body: BullButton.primary(label: 'Confirm payment', onPressed: () {}),
        ),
      ),
    );

    final button = find.bySemanticsLabel('Confirm payment');
    expect(button, findsOneWidget);
    final data = tester.getSemantics(button).getSemanticsData();
    expect(data.label, 'Confirm payment');
    expect(data.tooltip, isEmpty);
    expect(
      tester.getSemantics(button),
      isSemantics(
        label: 'Confirm payment',
        isButton: true,
        hasTapAction: true,
        isEnabled: true,
      ),
    );
    // A pointer user still gets the bubble; it is only kept out of the
    // semantics tree, so it is asserted as a widget rather than a tooltip
    // finder (an excluded bubble carries no semantics tooltip to find).
    final bubble = tester.widget<Tooltip>(find.byType(Tooltip));
    expect(bubble.message, 'Confirm payment');
    expect(bubble.excludeFromSemantics, isTrue);

    handle.dispose();
  });
}
