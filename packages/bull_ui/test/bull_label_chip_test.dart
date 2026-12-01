import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  testWidgets('a read-only chip stays compact', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(const BullLabelChip(label: 'Coffee')),
    );

    expect(find.byIcon(BullIcons.close), findsNothing);
    expect(tester.getSize(find.byType(BullLabelChip)).height, lessThan(48));
  });

  testWidgets('the remove control has a named 48 dp target', (tester) async {
    var removed = 0;
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        wrapWithTheme(
          BullLabelChip(
            label: 'Coffee',
            onRemove: () => removed++,
            removeTooltip: 'Delete',
          ),
        ),
      );

      final remove = find.bySemanticsLabel('Delete');
      expect(remove, findsOneWidget);
      expect(tester, meetsGuideline(androidTapTargetGuideline));
      expect(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(remove);
      expect(removed, 1);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('a text style sets the label size but keeps the theme colour', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const BullLabelChip(
          label: 'Coffee',
          textStyle: TextStyle(fontSize: 16, color: Color(0xFF00FF00)),
        ),
      ),
    );

    final style = tester.widget<Text>(find.text('Coffee')).style;
    expect(style?.fontSize, 16);
    expect(style?.color, testBullTheme.text);
  });

  testWidgets('removing shows progress and disables the remove control', (
    tester,
  ) async {
    var removed = 0;
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        wrapWithTheme(
          BullLabelChip(
            label: 'Coffee',
            onRemove: () => removed++,
            removeTooltip: 'Delete',
            isRemoving: true,
          ),
        ),
      );

      expect(find.byType(BullFadingLinearProgress), findsOneWidget);
      final remove = find.bySemanticsLabel('Delete');
      expect(
        tester.getSemantics(remove),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      await tester.tap(remove, warnIfMissed: false);
      expect(removed, 0);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('a long press shows the full text', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const BullLabelChip(label: 'Rent from…', tooltip: 'Rent from Sam'),
      ),
    );

    await tester.longPress(find.text('Rent from…'));
    await tester.pumpAndSettle();
    expect(find.text('Rent from Sam'), findsOneWidget);
  });

  testWidgets('a removable chip grows with large text instead of clipping', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      wrapWithTheme(
        BullLabelChip(
          label: 'Coffee',
          onRemove: () {},
          removeTooltip: 'Delete',
        ),
      ),
    );

    final chip = tester.getRect(find.byType(BullLabelChip));
    final text = tester.getRect(find.text('Coffee'));
    expect(chip.height, greaterThan(48));
    expect(text.top, greaterThanOrEqualTo(chip.top));
    expect(text.bottom, lessThanOrEqualTo(chip.bottom));
  });
}
