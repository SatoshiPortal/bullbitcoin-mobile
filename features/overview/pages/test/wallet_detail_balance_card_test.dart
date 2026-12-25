import 'package:overview_pages/overview_pages.dart'
    show
        OverviewLocalizations,
        WalletDetailBalanceAmount,
        WalletDetailBalanceCard;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  Future<void> mount(WidgetTester tester, {required int balanceSat}) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: testBullExtensions,
          textTheme: testBullTypography.toTextTheme(),
        ),
        localizationsDelegates: const [
          OverviewLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: Scaffold(
            body: WalletDetailBalanceCard(
              balanceText: WalletDetailBalanceAmount(balanceSat: balanceSat),
              fiatBalance: const Text('1,560.00 CAD'),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a long balance and fiat quote fit the detail rail', (
    tester,
  ) async {
    await mount(tester, balanceSat: 123456789123);

    expect(tester.takeException(), isNull);
    final card = tester.getRect(find.byType(WalletDetailBalanceCard));
    final amount = tester.getRect(find.text('123,456,789,123'));
    final unit = tester.getRect(find.text('SATS'));
    final quote = tester.getRect(find.text('1,560.00 CAD'));
    expect(amount.left, quote.left);
    expect(unit.right, lessThan(card.right));
    expect(quote.top, greaterThanOrEqualTo(amount.bottom));
  });

  testWidgets('a short balance keeps its full size', (tester) async {
    await mount(tester, balanceSat: 21000);

    expect(tester.takeException(), isNull);
    expect(find.text('SATS'), findsOneWidget);
    expect(
      tester.getRect(find.text('21,000')).height,
      greaterThan(20),
      reason: 'Scaling down must not shrink a balance that already fits.',
    );
  });
}
