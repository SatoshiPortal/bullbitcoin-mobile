import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/inputs/input_frame.dart' show inputUnitStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget harness({
    required Widget child,
    Brightness brightness = Brightness.dark,
    double textScale = 1.0,
    double? width,
  }) => MaterialApp(
    theme: AppTheme.themeData(
      brightness == Brightness.dark ? AppThemeType.dark : AppThemeType.light,
    ),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Center(
          child: width == null ? child : SizedBox(width: width, child: child),
        ),
      ),
    ),
  );

  for (final brightness in [Brightness.dark, Brightness.light]) {
    testWidgets(
      'matches boxed input unit style and muted colour in $brightness',
      (tester) async {
        await tester.pumpWidget(
          harness(
            brightness: brightness,
            child: Builder(
              builder: (context) => BullAmountText(
                amount: '250,000',
                unit: 'sats',
                style: context.bullType.subtitle,
              ),
            ),
          ),
        );
        final textWidget = tester.widget<Text>(find.byType(Text));
        final root = textWidget.textSpan as TextSpan;
        final unitSpan = root.children?.single as TextSpan;
        final context = tester.element(find.byType(BullAmountText));
        final expected = inputUnitStyle(
          context,
          context.bullType.subtitle,
          'sats',
        );
        expect(root.text, '250,000 ');
        expect(unitSpan.text, 'SATS');
        expect(unitSpan.style, expected);
        expect(unitSpan.style?.color, context.bull.textMuted);
        expect(unitSpan.style?.fontFamily, context.bullType.display.fontFamily);
        expect(textWidget.semanticsLabel, '250,000 sats');
      },
    );
  }

  testWidgets('exposes one combined semantics label and scales at 1.3x', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        harness(
          textScale: 1.3,
          width: 320,
          child: const BullAmountText(
            amount: '21,000,000.00000000',
            unit: 'BTC',
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('21,000,000.00000000 BTC'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('summary slots preserve color, size, alignment and the mask', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    Future<void> pump(bool hidden) => tester.pumpWidget(
      harness(
        textScale: 1.3,
        width: 320,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: BullSummaryRow(
            label: 'Total',
            value: hidden
                ? const Text('•••• BTC')
                : const BullAmountText(
                    amount: '−21,000,000.00000000',
                    unit: 'BTC',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                  ),
          ),
        ),
      ),
    );
    await pump(false);
    final finder = find.byType(BullAmountText);
    final context = tester.element(finder);
    final text = tester.widget<Text>(
      find.descendant(of: finder, matching: find.byType(Text)),
    );
    final digits = text.style;
    final unit = (text.textSpan as TextSpan).children?.single as TextSpan;
    final rowStyle = context.bullType.label.copyWith(
      fontWeight: FontWeight.w700,
      color: context.bull.text,
    );
    expect(digits?.fontSize, rowStyle.fontSize);
    expect(digits?.color, rowStyle.color);
    expect(digits?.fontWeight, FontWeight.w700);
    expect(unit.style, inputUnitStyle(context, rowStyle, 'BTC'));
    expect(text.textAlign, TextAlign.end);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(find.bySemanticsLabel('−21,000,000.00000000 BTC'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await pump(true);
    expect(finder, findsNothing);
    expect(find.bySemanticsLabel('•••• BTC'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('fee detail slots speak the original amount at a narrow width', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        harness(
          width: 320,
          textScale: 1.3,
          child: const BullFeeSheet(
            title: 'Fee details',
            rows: [],
            total: BullFeeLine(
              label: 'Total',
              value: '−21,000,000.00000000 BTC',
              valueWidget: BullAmountText(
                amount: '−21,000,000.00000000',
                unit: 'BTC',
                textAlign: TextAlign.end,
              ),
              detail: '0.12 USD',
              detailWidget: BullAmountText(amount: '0.12', unit: 'USD'),
            ),
            explanation: '',
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('−21,000,000.00000000 BTC'), findsOneWidget);
      expect(find.bySemanticsLabel('0.12 USD'), findsOneWidget);
      final detail = find.byWidgetPredicate(
        (widget) => widget is BullAmountText && widget.label == '0.12 USD',
      );
      final text = tester.widget<Text>(
        find.descendant(of: detail, matching: find.byType(Text)),
      );
      final context = tester.element(detail);
      expect(text.style?.fontSize, context.bullType.caption.fontSize);
      expect(
        (text.textSpan as TextSpan).children?.single.style,
        inputUnitStyle(context, context.bullType.caption, 'USD'),
      );
    } finally {
      semantics.dispose();
    }
  });
}
