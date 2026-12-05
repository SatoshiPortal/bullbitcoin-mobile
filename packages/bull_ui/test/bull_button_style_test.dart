import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(ThemeData theme, Widget child) => MaterialApp(
  theme: theme,
  home: Scaffold(body: Center(child: child)),
);

double _heightOf(WidgetTester tester) =>
    tester.getSize(find.byType(InkWell)).height;

/// The label style the button hands to [BullText]; the rendered text may shrink
/// it, so the source style is the honest reading of size, weight and tracking.
TextStyle? _labelStyleOf(WidgetTester tester) =>
    tester.widget<BullText>(find.byType(BullText)).style;

void main() {
  final standard = AppTheme.themeData(AppThemeType.light);
  final fieldManual = AppTheme.fieldManual(AppThemeType.light);

  testWidgets("the default theme keeps Bull's button unchanged", (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(standard, BullButton.primary(label: 'Send', onPressed: () {})),
    );

    expect(_heightOf(tester), 52);
    final label = _labelStyleOf(tester);
    expect(label?.fontSize, 18);
    expect(label?.fontWeight, FontWeight.w700);
    expect(label?.letterSpacing, 0);
    expect(find.text('Send'), findsOneWidget);
    expect(find.text('SEND'), findsNothing);
  });

  testWidgets('the Field Manual preset restyles the same button', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(fieldManual, BullButton.primary(label: 'Send', onPressed: () {})),
    );

    expect(_heightOf(tester), 54);
    final label = _labelStyleOf(tester);
    expect(label?.fontSize, 14);
    expect(label?.fontWeight, FontWeight.w700);
    expect(label?.letterSpacing, 1.4);
    expect(find.text('SEND'), findsOneWidget);
    expect(find.text('Send'), findsNothing);
  });

  testWidgets('a compact button is 48 px under the preset', (tester) async {
    await tester.pumpWidget(
      _app(
        fieldManual,
        BullButton.secondary(label: 'OK', compact: true, onPressed: () {}),
      ),
    );

    expect(_heightOf(tester), 48);
    expect(find.text('OK'), findsOneWidget);
  });

  for (final (name, theme) in [
    ('default', standard),
    ('Field Manual', fieldManual),
  ]) {
    testWidgets('an explicit height wins in the $name theme', (tester) async {
      await tester.pumpWidget(
        _app(
          theme,
          BullButton.primary(label: 'Send', height: 64, onPressed: () {}),
        ),
      );

      expect(_heightOf(tester), 64);
    });

    testWidgets('a legacy big button follows the $name height', (tester) async {
      await tester.pumpWidget(
        _app(
          theme,
          BullButton.big(
            label: 'Big',
            bgColor: const Color(0xFF000000),
            textColor: const Color(0xFFFFFFFF),
            onPressed: () {},
          ),
        ),
      );

      expect(_heightOf(tester), name == 'default' ? 52 : 54);
    });
  }

  testWidgets('a textStyle override keeps its size but still uppercases', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        fieldManual,
        BullButton.primary(
          label: 'Pay',
          textStyle: const TextStyle(fontSize: 20),
          onPressed: () {},
        ),
      ),
    );

    expect(_labelStyleOf(tester)?.fontSize, 20);
    expect(find.text('PAY'), findsOneWidget);
    expect(find.text('Pay'), findsNothing);
  });
}
