import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/funding/ui/screens/fund_methods_page.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the header is centred while the methods load', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: FundMethodsPage(
          view: const FundMethodsLoading(null),
          onEvent: (_) {},
        ),
      ),
    );
    await tester.pump();
    final centre = tester.getCenter(find.byType(Scaffold)).dx;
    expect(tester.getCenter(find.byType(CircleAvatar)).dx, centre);
    final labels = ExchangeLocalizations.of(
      tester.element(find.byType(FundMethodsPage)),
    );
    expect(
      tester.getCenter(find.text(labels.fundExchangeAccountTitle)).dx,
      centre,
    );
  });
}
