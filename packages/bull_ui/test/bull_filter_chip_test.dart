import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Center, InkWell;

import 'test_app.dart';

void main() {
  testWidgets('removable chip invokes onRemove from its close target', (
    tester,
  ) async {
    var removed = false;
    await tester.pumpWidget(
      wrapWithTheme(
        BullFilterChip(label: 'Date', onRemove: () => removed = true),
      ),
    );

    await tester.tap(find.byIcon(BullIcons.close));
    expect(removed, isTrue);
  });

  testWidgets('removable chip is removed by a tap on its label', (
    tester,
  ) async {
    var removed = false;
    await tester.pumpWidget(
      wrapWithTheme(
        BullFilterChip(label: 'Date', onRemove: () => removed = true),
      ),
    );

    await tester.tap(find.text('Date'));
    expect(removed, isTrue);
  });

  testWidgets('removable chip offers a named 48 dp remove target', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(BullFilterChip(label: 'Date', onRemove: () {})),
    );

    final target = find.byTooltip('Delete');
    expect(target, findsOneWidget);
    final size = tester.getSize(target);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });

  testWidgets('selectable chip invokes whole-chip selection semantics', (
    tester,
  ) async {
    bool? selected;
    await tester.pumpWidget(
      wrapWithTheme(
        BullFilterChip.selectable(
          label: 'Info',
          selected: false,
          onSelected: (value) => selected = value,
        ),
      ),
    );

    await tester.tap(find.text('Info'));
    expect(selected, isTrue);
    expect(find.byIcon(BullIcons.close), findsNothing);
  });

  for (final isSelected in [false, true]) {
    testWidgets('selectable chip is one named node (selected: $isSelected)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        wrapWithTheme(
          BullFilterChip.selectable(
            label: 'Info',
            selected: isSelected,
            onSelected: (_) {},
          ),
        ),
      );

      expect(
        tester.getSemantics(find.bySemanticsLabel('Info')),
        matchesSemantics(
          label: 'Info',
          isButton: true,
          hasSelectedState: true,
          isSelected: isSelected,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });
  }

  testWidgets('selectable chip enforces a 48 dp minimum tap target', (
    tester,
  ) async {
    bool? selected;
    await tester.pumpWidget(
      wrapWithTheme(
        Center(
          child: BullFilterChip.selectable(
            label: 'Info',
            selected: false,
            onSelected: (value) => selected = value,
          ),
        ),
      ),
    );

    final chip = find.byType(BullFilterChip);
    final size = tester.getSize(chip);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));

    final rect = tester.getRect(chip);
    await tester.tapAt(Offset(rect.center.dx, rect.top + 1));
    expect(selected, isTrue);
  });

  testWidgets('the ripple stays on the visible chip and a tap counts once', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        Center(
          child: BullFilterChip.selectable(
            label: 'Info',
            selected: false,
            onSelected: (_) => taps++,
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byType(InkWell)).height, lessThan(48));
    expect(tester.getSize(find.byType(BullFilterChip)).height, 48);
    await tester.tap(find.text('Info'));
    expect(taps, 1);
  });
}
