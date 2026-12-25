import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeLocalizations, ExchangeSuccessIcon;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, Icons, MaterialApp, Scaffold;

void main() {
  Widget wrapTheme(Brightness brightness, Widget child) => MaterialApp(
    theme: testBullThemeData(brightness),
    localizationsDelegates: const [
      ExchangeLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  for (final type in Brightness.values) {
    testWidgets('ExchangeSuccessIcon uses onSuccess ($type)', (tester) async {
      await tester.pumpWidget(
        wrapTheme(type, const ExchangeSuccessIcon(Icons.bolt)),
      );
      final icon = find.byType(BullIcon);
      expect(
        tester.widget<BullIcon>(icon).color,
        tester.element(icon).bull.onSuccess,
      );
    });
  }
}
