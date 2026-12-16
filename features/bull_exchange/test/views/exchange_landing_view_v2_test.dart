import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/exchange_landing_copy.dart';
import 'package:bull_exchange/src/views/exchange_landing_view_v2.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final theme in AppThemeType.values) {
    testWidgets('the website-only wordmark retains its style in $theme', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(theme),
          localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
          supportedLocales: ExchangeLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => ExchangeLandingViewV2(
              copy: ExchangeLandingCopy.of(context),
              onExit: () {},
            ),
          ),
        ),
      );
      final wordmark = find.text('BULL BITCOIN');
      final context = tester.element(wordmark);
      expect(
        tester.renderObject<RenderParagraph>(wordmark).text.style,
        TextStyle(
          inherit: false,
          fontFamily: 'Bebas Neue',
          fontSize: 64,
          color: context.bull.primary,
          fontWeight: FontWeight.w400,
          letterSpacing: 0,
          textBaseline: TextBaseline.alphabetic,
          height: 1.4,
          leadingDistribution: TextLeadingDistribution.even,
        ),
      );
    });
  }
}
