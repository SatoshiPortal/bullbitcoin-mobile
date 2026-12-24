import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeLocalizations, ExchangeSuccessIcon;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Icons, MaterialApp, Scaffold;

void main() {
  Widget wrapTheme(AppThemeType type, Widget child) => MaterialApp(
    theme: AppTheme.themeData(type),
    localizationsDelegates: const [
      ExchangeLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  for (final (type, colors) in [
    (AppThemeType.light, AppColors.light),
    (AppThemeType.dark, AppColors.dark),
  ]) {
    testWidgets('ExchangeSuccessIcon uses onSuccess ($type)', (tester) async {
      await tester.pumpWidget(
        wrapTheme(type, const ExchangeSuccessIcon(Icons.bolt)),
      );
      final icon = tester.widget<BullIcon>(find.byType(BullIcon));
      expect(icon.color, colors.onSuccess);
    });
  }
}
