import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget wrap(
    Widget child, {
    double textScale = 1.0,
    TextDirection direction = TextDirection.ltr,
  }) {
    return MaterialApp(
      theme: AppTheme.themeData(AppThemeType.light),
      home: Directionality(
        textDirection: direction,
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  void setViewport(
    WidgetTester tester, {
    double width = 402,
    double height = 874,
  }) {
    tester.view.physicalSize = Size(width * 2, height * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  testWidgets('value and chevron stay flush against the LTR outer edge', (
    tester,
  ) async {
    setViewport(tester);
    await tester.pumpWidget(
      wrap(BullListRow(title: 'Exchange', value: 'On', onTap: () {})),
    );

    final rowRect = tester.getRect(find.byType(BullListRow));
    final valueRect = tester.getRect(find.text('On'));
    final chevronRect = tester.getRect(find.byType(BullGlyph));

    expect(chevronRect.right, closeTo(rowRect.right, 1.0));
    expect(chevronRect.left - valueRect.right, closeTo(BullSpacing.xs, 1.0));
  });

  testWidgets('long title plus long value does not overflow', (tester) async {
    setViewport(tester);
    await tester.pumpWidget(
      wrap(
        BullListRow(
          title: 'Very long row title that wraps across multiple lines cleanly',
          value: '6 Carrer Callaueta, Andorra la Vella AD500',
          onTap: () {},
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('textScaler 2.0 does not overflow', (tester) async {
    setViewport(tester);
    await tester.pumpWidget(
      wrap(
        BullListRow(
          title: 'Fee estimates from',
          value: 'Mempool',
          onTap: () {},
        ),
        textScale: 2.0,
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('works inside IntrinsicHeight without assertion', (tester) async {
    setViewport(tester);
    await tester.pumpWidget(
      wrap(
        IntrinsicHeight(
          child: BullListRow(title: 'Price', value: '95,000 USD', onTap: () {}),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('row height stays intrinsic under a bounded parent', (
    tester,
  ) async {
    setViewport(tester);
    await tester.pumpWidget(
      wrap(
        Align(
          alignment: Alignment.topLeft,
          child: Container(
            constraints: const BoxConstraints(maxHeight: 180),
            child: const BullListRow(title: 'Price', value: '95,000 USD'),
          ),
        ),
      ),
    );

    expect(
      tester.getSize(find.byType(BullListRow)).height,
      closeTo(BullSizes.row, 1.0),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'value is separated from a trailing control by the standard gap',
    (tester) async {
      setViewport(tester);
      await tester.pumpWidget(
        wrap(
          BullListRow(
            title: 'Export transactions',
            leading: Container(width: 24, height: 24),
            value: 'CSV',
            trailing: IconButton(
              key: const Key('trailing'),
              onPressed: () {},
              icon: const BullGlyph(BullGlyphShape.close),
            ),
          ),
        ),
      );

      final rowRect = tester.getRect(find.byType(BullListRow));
      final valueRect = tester.getRect(find.text('CSV'));
      final trailingRect = tester.getRect(find.byKey(const Key('trailing')));

      expect(trailingRect.right, closeTo(rowRect.right, 1.0));
      expect(trailingRect.left - valueRect.right, closeTo(BullSpacing.sm, 1.0));
    },
  );

  testWidgets('value touches the outer edge when the chevron is hidden', (
    tester,
  ) async {
    setViewport(tester);
    await tester.pumpWidget(
      wrap(
        BullListRow(
          title: 'Exchange statistics',
          value: '12',
          showChevron: false,
          onTap: () {},
        ),
      ),
    );

    final rowRect = tester.getRect(find.byType(BullListRow));
    final valueRect = tester.getRect(find.text('12'));

    expect(find.byType(BullGlyph), findsNothing);
    expect(valueRect.right, closeTo(rowRect.right, 1.0));
  });

  testWidgets('value and chevron stay flush against the RTL outer edge', (
    tester,
  ) async {
    setViewport(tester, width: 320);
    await tester.pumpWidget(
      wrap(
        BullListRow(
          title: 'Fee estimates from',
          value: 'Mempool',
          onTap: () {},
        ),
        direction: TextDirection.rtl,
      ),
    );

    final rowRect = tester.getRect(find.byType(BullListRow));
    final valueRect = tester.getRect(find.text('Mempool'));
    final chevronRect = tester.getRect(find.byType(BullGlyph));

    expect(chevronRect.left, closeTo(rowRect.left, 1.0));
    expect(valueRect.left - chevronRect.right, closeTo(BullSpacing.xs, 1.0));
    expect(tester.takeException(), isNull);
  });
}
