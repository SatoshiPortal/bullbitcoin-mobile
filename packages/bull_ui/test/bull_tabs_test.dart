import 'dart:ui' show Tristate;

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

const _items = [
  BullTabItem(label: 'Lightning'),
  BullTabItem(label: 'Bitcoin'),
  BullTabItem(label: 'Liquid'),
];

Widget _tabs({
  List<BullTabItem> items = _items,
  int selectedIndex = 0,
  ValueChanged<int>? onSelected,
}) {
  return wrapWithTheme(
    Center(
      child: SizedBox(
        width: 320,
        child: BullTabs(
          items: items,
          selectedIndex: selectedIndex,
          onSelected: onSelected ?? (_) {},
        ),
      ),
    ),
  );
}

void main() {
  group('BullTabs', () {
    testWidgets('renders three labels in caps', (tester) async {
      await tester.pumpWidget(_tabs());

      expect(find.text('LIGHTNING'), findsOneWidget);
      expect(find.text('BITCOIN'), findsOneWidget);
      expect(find.text('LIQUID'), findsOneWidget);
      expect(find.text('Lightning'), findsNothing);
      expect(find.text('Bitcoin'), findsNothing);
      expect(find.text('Liquid'), findsNothing);
    });

    testWidgets('underlines exactly one tab with a 3 px bar', (tester) async {
      await tester.pumpWidget(_tabs(selectedIndex: 1));

      final underline = find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox && widget.color == testBullTheme.primary,
      );
      expect(underline, findsOneWidget);
      expect(tester.getSize(underline).height, BullTabs.underlineHeight);

      // The bar sits on the second third, flush with the bottom edge.
      final row = tester.getRect(find.byType(BullTabs));
      final bar = tester.getRect(underline);
      const third = 320 / 3;
      expect(bar.left - row.left, moreOrLessEquals(third));
      expect(bar.right - row.left, moreOrLessEquals(2 * third));
      expect(bar.bottom, moreOrLessEquals(row.bottom));
    });

    testWidgets('fires onSelected with the tapped tab index once', (
      tester,
    ) async {
      final taps = <int>[];
      await tester.pumpWidget(_tabs(onSelected: taps.add));

      await tester.tap(find.text('BITCOIN'));
      await tester.pumpAndSettle();

      expect(taps, [1]);
    });

    testWidgets('exposes one selected tab and two unselected', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_tabs(selectedIndex: 0));

      final selected = tester.getSemantics(find.bySemanticsLabel('Lightning'));
      expect(selected.flagsCollection.isSelected, Tristate.isTrue);
      expect(selected.flagsCollection.isButton, isTrue);

      for (final label in ['Bitcoin', 'Liquid']) {
        final node = tester.getSemantics(find.bySemanticsLabel(label));
        expect(node.flagsCollection.isSelected, Tristate.isFalse);
        expect(node.flagsCollection.isButton, isTrue);
      }
      semantics.dispose();
    });

    testWidgets('draws icons when provided and none otherwise', (tester) async {
      await tester.pumpWidget(
        _tabs(
          items: const [
            BullTabItem(label: 'Lightning', icon: BullIcons.swapHoriz),
            BullTabItem(label: 'Bitcoin', icon: BullIcons.currencyBitcoin),
            BullTabItem(label: 'Liquid', icon: BullIcons.lockOpen),
          ],
        ),
      );

      expect(find.byIcon(BullIcons.swapHoriz), findsOneWidget);
      expect(find.byType(Icon), findsNWidgets(3));

      await tester.pumpWidget(_tabs());

      expect(find.byType(Icon), findsNothing);
    });

    testWidgets('does not overflow a long label at 3x in 320 px', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithTheme(
          const MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(3)),
            child: Center(
              child: SizedBox(
                width: 320,
                child: BullTabs(
                  items: [
                    BullTabItem(label: 'A very long network name'),
                    BullTabItem(label: 'Another long network name'),
                    BullTabItem(label: 'A third long network name'),
                  ],
                  selectedIndex: 0,
                  onSelected: _noop,
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('asserts an out-of-range selected index', (tester) async {
      await tester.pumpWidget(_tabs(selectedIndex: 3));

      expect(tester.takeException(), isA<AssertionError>());
    });

    testWidgets('asserts at least one tab', (tester) async {
      await tester.pumpWidget(_tabs(items: const []));

      expect(tester.takeException(), isA<AssertionError>());
    });
  });
}

void _noop(int _) {}
