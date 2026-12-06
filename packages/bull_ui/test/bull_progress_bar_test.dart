import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const key = ValueKey('bull-progress-bar');

  Future<void> pumpBar(
    WidgetTester tester, {
    double value = 0.5,
    double height = 4,
    Color? color,
    Color? trackColor,
    String? semanticLabel,
  }) {
    return tester.pumpWidget(
      wrapWithTheme(
        Center(
          child: SizedBox(
            width: 200,
            child: BullProgressBar(
              key: key,
              value: value,
              height: height,
              color: color,
              trackColor: trackColor,
              semanticLabel: semanticLabel,
            ),
          ),
        ),
      ),
    );
  }

  // The bar paints the track first, then the fill.
  Finder painted(int index) => find
      .descendant(of: find.byKey(key), matching: find.byType(ColoredBox))
      .at(index);

  double fillWidth(WidgetTester tester) => tester.getSize(painted(1)).width;

  group('BullProgressBar', () {
    testWidgets('draws no fill at 0, half at 0.5 and full at 1', (
      tester,
    ) async {
      await pumpBar(tester, value: 0);
      expect(fillWidth(tester), 0);

      await pumpBar(tester, value: 0.5);
      expect(fillWidth(tester), 100);

      await pumpBar(tester, value: 1);
      expect(fillWidth(tester), 200);
    });

    testWidgets('clamps values outside 0..1', (tester) async {
      await pumpBar(tester, value: -0.5);
      expect(fillWidth(tester), 0);

      await pumpBar(tester, value: 1.5);
      expect(fillWidth(tester), 200);
    });

    testWidgets('takes both colours from the theme and lets callers override', (
      tester,
    ) async {
      await pumpBar(tester);
      expect(
        tester.widget<ColoredBox>(painted(1)).color,
        testBullTheme.primary,
      );
      expect(tester.widget<ColoredBox>(painted(0)).color, testBullTheme.border);

      const fill = Color(0xFF00FF00);
      const track = Color(0xFF0000FF);
      await pumpBar(tester, color: fill, trackColor: track);
      expect(tester.widget<ColoredBox>(painted(1)).color, fill);
      expect(tester.widget<ColoredBox>(painted(0)).color, track);
    });

    testWidgets('exposes one progress node with the rounded percentage', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpBar(tester, semanticLabel: 'Swap progress');

      final finder = find.bySemanticsLabel('Swap progress');
      expect(finder, findsOneWidget);
      expect(tester.getSemantics(finder).value, '50%');

      await pumpBar(tester, value: 1.5, semanticLabel: 'Swap progress');
      expect(tester.getSemantics(finder).value, '100%');
      handle.dispose();
    });

    testWidgets('is 4 px thick by default and takes an override', (
      tester,
    ) async {
      await pumpBar(tester);
      expect(tester.getSize(find.byKey(key)).height, 4);

      await pumpBar(tester, height: 7);
      expect(tester.getSize(find.byKey(key)).height, 7);
    });
  });
}
