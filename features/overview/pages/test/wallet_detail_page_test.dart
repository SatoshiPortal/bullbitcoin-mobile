import 'package:overview_pages/overview_pages.dart'
    show
        OverviewLocalizations,
        WalletDetailBalanceAmount,
        WalletDetailBalanceCard,
        WalletDetailPage;
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  testWidgets('tapping the wallet balance switches history units in sync', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.dark),
        localizationsDelegates: const [
          OverviewLocalizations.delegate,
          bullUiLocalizationsDelegate,
        ],
        home: BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: WalletDetailPage(
            wallet: (
              name: 'Bitcoin',
              balanceSat: 1250000,
              isLoading: false,
              isLiquid: false,
              watchOnly: false,
            ),
            onSettings: null,
            onRefresh: (_) async {},
            balanceCard: (_) => const WalletDetailBalanceCard(
              balanceText: WalletDetailBalanceAmount(balanceSat: 1250000),
              fiatBalance: SizedBox.shrink(),
            ),
            consolidation: (_) => const SizedBox.shrink(),
            coinsEntry: (_) => const SizedBox.shrink(),
            liquidDisclosure: (_) => const SizedBox.shrink(),
            history: (_) => SliverToBoxAdapter(
              child: BullAmount.signedSats(
                250000,
                interactive: false,
                contentBuilder: (context, unit, hidden) => Text(
                  bullSatsMagnitude(250000, unit, bullDateLocale(context)),
                ),
              ),
            ),
            onReceive: null,
            onSend: null,
          ),
        ),
      ),
    );

    expect(find.text('1,250,000'), findsOneWidget);
    expect(find.text('250,000'), findsOneWidget);

    await tester.tap(find.text('1,250,000'));
    await tester.pump();

    expect(find.text('0.0125'), findsOneWidget);
    expect(find.text('0.0025'), findsOneWidget);
  });
}
