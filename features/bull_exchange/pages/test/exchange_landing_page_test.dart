import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeLandingData,
        ExchangeLandingPage,
        ExchangeLocalizations,
        ExchangeWebsiteOnlyData,
        ExchangeWebsiteOnlyPage;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _landing = ExchangeLandingData(
  headline: 'Buy\nSell\nPay bills',
  subline: 'Bitcoin goes straight to your wallet.',
  disclaimer: 'Availability depends on your country.',
  signInLabel: 'Sign in',
);

const _websiteOnly = ExchangeWebsiteOnlyData(
  headline: 'Bull\nexchange',
  body: 'Exchange services are not available in the app.',
  caption: 'Buy, sell and pay on the website.',
  openWebsiteLabel: 'Go to the exchange website',
);

Widget _app(Widget home, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? ThemeData(extensions: testBullExtensions),
  localizationsDelegates: const [
    ExchangeLocalizations.delegate,
    ...bullUiLocalizationsDelegates,
  ],
  home: home,
);

void main() {
  testWidgets('the landing keeps its own line breaks in the wordmark', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        _app(
          ExchangeLandingPage(
            data: _landing,
            onSignIn: () {},
            onCreateAccount: () {},
            onExit: () {},
          ),
        ),
      );
      expect(find.text('BUY\nSELL\nPAY BILLS'), findsOneWidget);
      expect(find.bySemanticsLabel('Buy Sell Pay bills'), findsOneWidget);
      expect(
        find.text('Bitcoin goes straight to your wallet.'),
        findsOneWidget,
      );
      expect(
        find.text('Availability depends on your country.'),
        findsOneWidget,
      );
    } finally {
      semantics.dispose();
    }
  });

  for (final theme in AppThemeType.values) {
    testWidgets('the landing names its controls in $theme', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        var signIns = 0;
        var creates = 0;
        var exits = 0;
        await tester.pumpWidget(
          _app(
            ExchangeLandingPage(
              data: _landing,
              onSignIn: () => signIns++,
              onCreateAccount: () => creates++,
              onExit: () => exits++,
            ),
            theme: AppTheme.themeData(theme),
          ),
        );
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        await tester.tap(find.text('SIGN IN'));
        await tester.tap(find.text('CREATE ACCOUNT'));
        await tester.tap(find.byTooltip('Back'));
        expect((signIns, creates, exits), (1, 1, 1));
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets('website-only offers the website and the way back', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      var opens = 0;
      var exits = 0;
      await tester.pumpWidget(
        _app(
          ExchangeWebsiteOnlyPage(
            data: _websiteOnly,
            onOpenWebsite: () => opens++,
            onExit: () => exits++,
          ),
        ),
      );
      expect(find.text('BULL\nEXCHANGE'), findsOneWidget);
      expect(
        find.text('Exchange services are not available in the app.'),
        findsOneWidget,
      );
      expect(find.text('Buy, sell and pay on the website.'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await tester.tap(find.text('GO TO THE EXCHANGE WEBSITE'));
      await tester.tap(find.byTooltip('Back'));
      expect((opens, exits), (1, 1));
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
}
