import 'package:primitives/primitives.dart'
    show BitcoinNetwork, BitcoinUnit, LiquidNetwork, Network;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swap_feature/swap_feature.dart';
import 'package:swaps/swaps.dart';
import 'package:swap_pages/swap_pages.dart' show SwapLocalizations;
import 'package:transactions/setup.dart' show TransactionsLocalizations;

Swap _swap(SwapType type, {SwapStatus status = SwapStatus.paid}) {
  final created = DateTime.utc(2026, 1, type.index + 1);
  final Network network = switch (type) {
    SwapType.lightningToBitcoin ||
    SwapType.bitcoinToLightning ||
    SwapType.bitcoinToLiquid => BitcoinNetwork.regtest,
    SwapType.lightningToLiquid ||
    SwapType.liquidToLightning ||
    SwapType.liquidToBitcoin => LiquidNetwork.regtest,
  };
  return switch (type) {
    SwapType.lightningToBitcoin || SwapType.lightningToLiquid => Swap.lnReceive(
      id: type.name,
      keyIndex: 0,
      type: type,
      status: status,
      network: network,
      creationTime: created,
      receiveWalletId: 'receive-wallet',
      invoice: '',
    ),
    SwapType.liquidToLightning || SwapType.bitcoinToLightning => Swap.lnSend(
      id: type.name,
      keyIndex: 0,
      type: type,
      status: status,
      network: network,
      creationTime: created,
      sendWalletId: 'send-wallet',
      invoice: '',
      paymentAddress: 'lockup',
      paymentAmount: 1000,
    ),
    SwapType.liquidToBitcoin || SwapType.bitcoinToLiquid => Swap.chain(
      id: type.name,
      keyIndex: 0,
      type: type,
      status: status,
      network: network,
      creationTime: created,
      sendWalletId: 'send-wallet',
      receiveWalletId: 'receive-wallet',
      paymentAddress: 'lockup',
      paymentAmount: 1000,
    ),
  };
}

Future<void> _pump(
  WidgetTester tester,
  List<Swap> swaps, {
  Locale locale = const Locale('en'),
}) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.themeData(AppThemeType.light),
    locale: locale,
    supportedLocales: const [
      Locale('en'),
      Locale('es'),
      Locale('fr', 'CA'),
      Locale('de'),
    ],
    localizationsDelegates: const [
      SwapLocalizations.delegate,
      TransactionsLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    home: Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            for (final swap in swaps)
              HomeSwapNotice(key: ValueKey(swap.id), swap: swap),
          ],
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('each notice carries its direction, icon and amount', (
    tester,
  ) async {
    // Deliberately oldest first, opposite to Wallet's newest-first policy.
    final swaps = SwapType.values.map(_swap).toList();
    await _pump(tester, swaps, locale: const Locale('fr', 'CA'));

    final cards = tester
        .widgetList<BullHomeNotice>(find.byType(BullHomeNotice))
        .toList();
    expect(cards.map((card) => card.status), [
      'Paiement entrant',
      'Paiement entrant',
      'Envoi du paiement…',
      'Envoi du paiement…',
      'Échange en cours',
      'Échange en cours',
    ]);
    expect(cards.map((card) => card.detail), [
      'Lightning → BTC',
      'Lightning → L-BTC',
      'L-BTC → Lightning',
      'BTC → Lightning',
      'L-BTC → BTC',
      'BTC → L-BTC',
    ]);
    expect(cards.map((card) => card.icon), [
      Icons.arrow_downward,
      Icons.arrow_downward,
      Icons.arrow_upward,
      Icons.arrow_upward,
      Icons.swap_vert_rounded,
      Icons.swap_vert_rounded,
    ]);
    expect(
      cards.map((card) => (card.headline as BullAmount).interactive),
      everyElement(isFalse),
    );
    expect(
      (cards.last.headline as BullAmount).magnitude.value,
      BigInt.from(1000),
    );
  });

  testWidgets('the amount reads as plain text, unit included', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          SwapLocalizations.delegate,
          TransactionsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        home: BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: Scaffold(
            body: HomeSwapNotice(swap: _swap(SwapType.bitcoinToLiquid)),
          ),
        ),
      ),
    );

    expect(find.text('1,000 sats'), findsOneWidget);
    expect(find.byType(BullAmountText), findsNothing);
  });

  testWidgets('a swap that failed says so while its refund is pending', (
    tester,
  ) async {
    await _pump(tester, [
      _swap(SwapType.liquidToLightning, status: SwapStatus.refundable),
      _swap(SwapType.bitcoinToLiquid, status: SwapStatus.refundable),
    ]);
    expect(
      tester
          .widgetList<BullHomeNotice>(find.byType(BullHomeNotice))
          .map((card) => card.status),
      ['Payment failed', 'Swap failed'],
    );
  });

  for (final (locale, status) in [
    (const Locale('en'), 'Swap in progress'),
    (const Locale('es'), 'Intercambio en curso'),
    (const Locale('de'), 'Swap in progress'),
  ]) {
    testWidgets('home notice copy in ${locale.languageCode}', (tester) async {
      await _pump(tester, [_swap(SwapType.bitcoinToLiquid)], locale: locale);
      expect(find.text('$status · BTC → L-BTC'), findsOneWidget);
    });
  }
}
