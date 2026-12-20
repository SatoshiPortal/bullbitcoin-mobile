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

  testWidgets('value sits flush against the trailing chevron', (tester) async {
    setViewport(tester);
    await tester.pumpWidget(
      wrap(BullListRow(title: 'Exchange', value: 'On', onTap: () {})),
    );

    final valueRect = tester.getRect(find.text('On'));
    final chevronRect = tester.getRect(find.byType(BullGlyph));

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

  testWidgets('narrow 320dp viewport and RTL do not overflow', (tester) async {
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

    expect(tester.takeException(), isNull);
  });
}
