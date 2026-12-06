import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _header({
  String label = 'Recent',
  Widget? trailing,
  double width = 320,
  double textScale = 1,
}) {
  return wrapWithTheme(
    Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Center(
          child: SizedBox(
            width: width,
            child: BullSectionHeader(label: label, trailing: trailing),
          ),
        ),
      ),
    ),
  );
}

TextStyle _labelStyle(WidgetTester tester) {
  return tester.widget<Text>(find.text('RECENT')).style!;
}

void main() {
  group('BullSectionHeader', () {
    testWidgets('applies the caps and the muted eyebrow style', (tester) async {
      await tester.pumpWidget(_header());

      expect(find.text('RECENT'), findsOneWidget);
      expect(find.text('Recent'), findsNothing);
      final style = _labelStyle(tester);
      expect(style.color, testBullTheme.textMuted);
      expect(style.fontWeight, FontWeight.w700);
      expect(style.letterSpacing, BullTypography.eyebrowLetterSpacing);
      expect(style.fontSize, testBullTypography.caption.fontSize);
    });

    testWidgets('renders the trailing widget after the label', (tester) async {
      await tester.pumpWidget(_header(trailing: const Text('See all')));

      expect(find.text('See all'), findsOneWidget);
      expect(
        tester.getTopRight(find.text('See all')).dx,
        greaterThan(tester.getTopLeft(find.text('RECENT')).dx),
      );
    });

    testWidgets('defaults to the 24 over 2 rhythm of the prototype', (
      tester,
    ) async {
      await tester.pumpWidget(_header());

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Padding &&
              widget.padding == const EdgeInsets.only(top: 24, bottom: 2),
        ),
        findsOneWidget,
      );
    });

    testWidgets('ellipsizes a long label at 3x in 320 px', (tester) async {
      await tester.pumpWidget(
        _header(
          label: 'A very long section header that cannot fit on one line',
          textScale: 3,
        ),
      );

      expect(tester.takeException(), isNull);
      final label = tester.widget<Text>(
        find.textContaining('A VERY LONG SECTION HEADER'),
      );
      expect(label.maxLines, 1);
      expect(label.overflow, TextOverflow.ellipsis);
    });
  });
}
