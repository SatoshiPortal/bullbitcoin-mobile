import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:bull_ui/testing.dart' show testBullExtensions;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:swap_feature/src/widgets/swap_confirmation_details.dart';
import 'package:swaps/swaps.dart';

void main() {
  Swap chain({required int expectedOnchainAmount, required int boltzFee}) =>
      Swap.chain(
        id: 'swap-1',
        keyIndex: 0,
        type: SwapType.liquidToBitcoin,
        status: SwapStatus.pending,
        network: LiquidNetwork.mainnet,
        creationTime: DateTime.utc(2026),
        sendWalletId: 'liquid',
        receiveWalletId: 'bitcoin',
        paymentAddress: 'lq1lockup',
        paymentAmount: 100000,
        expectedOnchainAmount: expectedOnchainAmount,
        fees: SwapFees(
          boltzFee: boltzFee,
          lockupFee: 30,
          claimFee: 400,
          serverNetworkFees: 600,
        ),
      );

  Future<void> pump(
    WidgetTester tester,
    Swap swap, {
    bool showFeeWarnings = true,
  }) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: BullUiLocalizations.localizationsDelegates,
        home: Scaffold(
          body: SingleChildScrollView(
            child: SwapConfirmationDetails(
              sendWalletLabel: 'Instant',
              receiveWalletLabel: 'Secure',
              formattedBitcoinAmount: '0.001 BTC',
              swap: swap,
              showFeeWarnings: showFeeWarnings,
              fiatOf: (_) => null,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('an honest swap shows no fee warning', (tester) async {
    await pump(tester, chain(expectedOnchainAmount: 99150, boltzFee: 250));

    expect(find.text('High fee warning'), findsNothing);
    expect(find.text('Swap provider fee is high'), findsNothing);
  });

  testWidgets('a swap that delivers far less than it takes warns', (
    tester,
  ) async {
    await pump(tester, chain(expectedOnchainAmount: 1000, boltzFee: 250));

    expect(find.text('High fee warning'), findsOneWidget);
    expect(
      find.text('Total fee is 99.43% of the amount you are sending'),
      findsOneWidget,
    );
  });

  testWidgets('an exchange order shows neither warning', (tester) async {
    await pump(
      tester,
      chain(expectedOnchainAmount: 1000, boltzFee: 1500),
      showFeeWarnings: false,
    );

    expect(find.text('High fee warning'), findsNothing);
    expect(find.text('Swap provider fee is high'), findsNothing);
  });

  testWidgets('a provider fee above 1.5% warns with the share it takes', (
    tester,
  ) async {
    await pump(tester, chain(expectedOnchainAmount: 97400, boltzFee: 2000));

    expect(find.text('Swap provider fee is high'), findsOneWidget);
    expect(
      find.text(
        'The swap provider charges 2.00% of the amount, more than usual.',
      ),
      findsOneWidget,
    );
    expect(find.text('High fee warning'), findsNothing);
  });

  testWidgets('the provider fee warning comes before the total fee warning', (
    tester,
  ) async {
    await pump(tester, chain(expectedOnchainAmount: 90000, boltzFee: 2000));

    final provider = find.text('Swap provider fee is high');
    final total = find.text('High fee warning');
    expect(provider, findsOneWidget);
    expect(total, findsOneWidget);
    expect(
      tester.getTopLeft(provider).dy,
      lessThan(tester.getTopLeft(total).dy),
    );
  });
}
