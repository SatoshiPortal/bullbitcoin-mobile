import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Builder, Size;

import 'test_app.dart';

typedef _Selection = ({Set<String> kinds, int order});

void main() {
  Future<List<_Selection>> openSheet(WidgetTester tester) async {
    final changes = <_Selection>[];
    await tester.pumpWidget(
      wrapWithTheme(
        Builder(
          builder: (context) => BullFilterButton(
            active: false,
            onPressed: () => BullFilterSheet.show<_Selection>(
              context: context,
              selection: (kinds: const {}, order: 0),
              isActive: (selection) => selection.kinds.isNotEmpty,
              clear: (selection) => (kinds: const {}, order: selection.order),
              onChanged: changes.add,
              groups: (selection, select) => [
                BullFilterGroup<String>.multi(
                  title: 'Type',
                  showAll: true,
                  selected: selection.kinds,
                  options: const {'send': 'Send', 'buy': 'Buy'},
                  onChanged: (kinds) =>
                      select((kinds: kinds, order: selection.order)),
                ),
                BullFilterGroup<int>.single(
                  title: 'Order',
                  selected: selection.order,
                  options: const {0: 'Newest', 1: 'Oldest'},
                  onChanged: (order) =>
                      select((kinds: selection.kinds, order: order)),
                ),
              ],
            ),
          ),
        ),
        localizationsDelegates: bullUiLocalizationsDelegates,
      ),
    );
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    return changes;
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  bool selected(WidgetTester tester, String label) =>
      tester
          .getSemantics(find.bySemanticsLabel(label))
          .getSemanticsData()
          .flagsCollection
          .isSelected
          .toBoolOrNull() ??
      false;

  testWidgets('every tap applies at once and the sheet stays open', (
    tester,
  ) async {
    final changes = await openSheet(tester);
    expect(selected(tester, 'All'), isTrue);

    await tap(tester, 'Send');
    await tap(tester, 'Buy');
    await tap(tester, 'Oldest');
    expect(changes.map((change) => change.kinds), [
      {'send'},
      {'send', 'buy'},
      {'send', 'buy'},
    ]);
    expect(changes.last.order, 1);
    expect(selected(tester, 'All'), isFalse);
    expect(selected(tester, 'Send'), isTrue);
    expect(selected(tester, 'Oldest'), isTrue);
    expect(selected(tester, 'Newest'), isFalse);

    await tap(tester, 'All');
    expect(changes.last.kinds, isEmpty);
    expect(find.byType(BullFilterSheet), findsOneWidget);
  });

  testWidgets('the selected single option and All report nothing', (
    tester,
  ) async {
    final changes = await openSheet(tester);
    await tap(tester, 'Newest');
    await tap(tester, 'All');
    expect(changes, isEmpty);
  });

  testWidgets('Reset is enabled by a filter and clears only filters', (
    tester,
  ) async {
    final changes = await openSheet(tester);
    BullButton reset() => tester.widget(find.byType(BullButton));
    expect(reset().disabled, isTrue);
    await tap(tester, 'Oldest');
    expect(reset().disabled, isTrue);
    await tap(tester, 'Send');
    expect(reset().disabled, isFalse);

    await tester.tap(find.byType(BullButton));
    await tester.pumpAndSettle();
    expect(changes.last, (kinds: const <String>{}, order: 1));
    expect(reset().disabled, isTrue);
  });

  testWidgets('long labels take more rows and keep 48 dp targets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapWithTheme(
        BullFilterSheet(
          onReset: null,
          groups: [
            BullFilterGroup<int>.multi(
              selected: const {},
              options: const {
                0: 'A rather long option',
                1: 'Another long option',
                2: 'Yet another option',
              },
              onChanged: (_) {},
            ),
          ],
        ),
        localizationsDelegates: bullUiLocalizationsDelegates,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.widgetList(find.byType(BullMultiSegmented)).length,
      greaterThan(1),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });

  for (final active in [false, true]) {
    testWidgets('the button tells whether a filter is active ($active)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      var pressed = 0;
      await tester.pumpWidget(
        wrapWithTheme(
          BullFilterButton(
            tooltip: 'Filter logs',
            active: active,
            onPressed: () => pressed++,
          ),
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Filter logs')),
        isSemantics(
          isButton: true,
          hasSelectedState: true,
          isSelected: active,
          hasTapAction: true,
        ),
      );
      await tester.tap(find.byType(BullFilterButton));
      expect(pressed, 1);
      semantics.dispose();
    });
  }
}
