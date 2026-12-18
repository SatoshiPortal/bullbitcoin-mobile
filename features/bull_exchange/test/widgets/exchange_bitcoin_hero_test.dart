import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/widgets/exchange_bitcoin_hero.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  testWidgets('tapping the unit shows the amount in BTC, then sats', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: const Scaffold(
          body: ExchangeBitcoinHero(
            btc: 0.00055919,
            unit: BitcoinUnit.sats,
            fiat: 'for \$34.00',
          ),
        ),
      ),
    );
    final labels = ExchangeLocalizations.of(
      tester.element(find.byType(ExchangeBitcoinHero)),
    );
    expect(find.text('55,919'), findsOneWidget);

    await tester.tap(find.byTooltip(labels.exchangeShowAmountIn('BTC')));
    await tester.pump();
    expect(find.text('0.00055919'), findsOneWidget);

    await tester.tap(find.byTooltip(labels.exchangeShowAmountIn('sats')));
    await tester.pump();
    expect(find.text('55,919'), findsOneWidget);
  });
}
