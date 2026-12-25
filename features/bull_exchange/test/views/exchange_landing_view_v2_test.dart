import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/exchange_landing_copy.dart';
import 'package:bull_exchange/src/views/exchange_landing_view_v2.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeWebsiteOnlyPage;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final theme in AppThemeType.values) {
    testWidgets('website-only shows the website page in $theme', (
      tester,
    ) async {
      var exits = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(theme),
          localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
          supportedLocales: ExchangeLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => ExchangeLandingViewV2(
              copy: ExchangeLandingCopy.of(context),
              onExit: () => exits++,
            ),
          ),
        ),
      );
      expect(find.byType(ExchangeWebsiteOnlyPage), findsOneWidget);
      expect(find.text('BULL\nEXCHANGE'), findsOneWidget);
      expect(find.text('GO TO THE EXCHANGE WEBSITE'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      expect(exits, 1);
    });
  }
}
