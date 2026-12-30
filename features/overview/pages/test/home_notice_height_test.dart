import 'package:overview_pages/overview_pages.dart'
    show OverviewLocalizations, WalletCard, WalletCardKind;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

Future<void> _pump(WidgetTester tester, double textScale) => tester.pumpWidget(
  MaterialApp(
    theme: testBullThemeData(Brightness.light),
    localizationsDelegates: const [
      OverviewLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        textScaler: TextScaler.linear(textScale),
      ),
      child: BullAmountScope(
        snapshot: const BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: false,
          isReady: true,
        ),
        writeUnit: (_) async => true,
        child: Scaffold(
          body: Column(
            children: [
              BullHomeNotice(
                icon: Icons.swap_vert_rounded,
                headline: BullAmount.signedSats(26228, interactive: false),
                status: 'Swap in progress',
                detail: 'BTC → L-BTC',
                onTap: () {},
              ),
              WalletCard(
                kind: WalletCardKind.bitcoin,
                title: 'Secure Bitcoin',
                description: 'Bitcoin network',
                balanceSat: 26228,
                fiat: (context, style) => Text('\$25.00', style: style),
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    ),
  ),
);

void main() {
  for (final textScale in [1.0, 1.3, 2.0]) {
    testWidgets(
      'home notice is no taller than a wallet card at ${textScale}x',
      (tester) async {
        await _pump(tester, textScale);

        final notice = tester.getSize(find.byType(BullHomeNotice)).height;
        final card = tester.getSize(find.byType(WalletCard)).height;
        expect(notice, lessThanOrEqualTo(card));
        if (textScale == 1.0) expect(notice, BullSizes.homeCard);
      },
    );
  }

  testWidgets('home notice puts the detail on the status line', (tester) async {
    await _pump(tester, 1);

    expect(find.text('Swap in progress · BTC → L-BTC'), findsOneWidget);
    expect(find.text('BTC → L-BTC'), findsNothing);
  });
}
