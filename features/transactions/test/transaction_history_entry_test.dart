import 'package:transactions_pages/transactions_pages.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:label_editor/label_editor.dart' show LabelEditorLocalizations;
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/routes.dart' show TransactionsRoute;
import 'package:transactions/src/data/mappers/wallet_transaction_mapper.dart';
import 'package:transactions/src/widgets/transaction_history_entry.dart';
import 'package:transactions/testing.dart';

import 'presentation/animation_fixtures.dart' show orderSwap;

WalletTransaction _walletTx({
  required String txId,
  required int amountSat,
  WalletTransactionDirection direction = WalletTransactionDirection.outgoing,
  List<Label> labels = const [],
}) => WalletTransaction(
  walletId: 'w1',
  network: BitcoinNetwork.mainnet,
  direction: direction,
  status: WalletTransactionStatus.confirmed,
  txId: txId,
  amountSat: amountSat,
  feeSat: 100,
  vsize: 150,
  inputs: const [],
  outputs: const [],
  isRbf: false,
  labels: labels,
);

Future<void> _pump(
  WidgetTester tester,
  Transaction transaction, {
  bool walletScoped = true,
  double textScale = 1,
  bool hideAmounts = false,
}) => tester.pumpWidget(
  MultiBlocProvider(
    providers: [
      BitcoinPriceFixture.prices(currency: 'CAD', bitcoinPrice: 100000),
    ],
    child: MaterialApp(
      theme: AppTheme.themeData(AppThemeType.light),
      localizationsDelegates: const [
        ...TransactionsLocalizations.localizationsDelegates,
        TransactionsLocalizations.delegate,
        LabelEditorLocalizations.delegate,
        bullUiLocalizationsDelegate,
      ],
      supportedLocales: TransactionsLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child ?? const SizedBox.shrink(),
      ),
      home: BullAmountScope(
        snapshot: BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: hideAmounts,
          isReady: true,
        ),
        writeUnit: (_) async => true,
        child: Scaffold(
          body: TransactionHistoryEntry(
            transaction,
            onDetailsClosed: () {},
            walletScoped: walletScoped,
          ),
        ),
      ),
    ),
  ),
);

void main() {
  Swap chainSwap({required SwapStatus status, int amount = 50000}) =>
      Swap.chain(
        id: 'chain',
        keyIndex: 0,
        type: SwapType.bitcoinToLiquid,
        status: status,
        network: BitcoinNetwork.mainnet,
        creationTime: DateTime.utc(2026),
        sendWalletId: 'w1',
        paymentAddress: 'lockup-fixture',
        paymentAmount: amount,
      );

  testWidgets('an emergency exit fee shows the fee it paid', (tester) async {
    await _pump(
      tester,
      Transaction(
        walletTransaction: _walletTx(
          txId: 'exit-fee',
          amountSat: 0,
          labels: [
            Label.tx(
              id: 1,
              transactionId: 'exit-fee',
              label: LabelSystem.arkExitFee.label,
            ),
          ],
        ),
      ),
    );
    expect(find.text('-100'), findsOneWidget);
  });

  for (final (direction, amount, shown) in [
    // The exit's own fee output paid 10 of the 100.
    (WalletTransactionDirection.outgoing, -10, '-90'),
    // It held 16 more than the fee.
    (WalletTransactionDirection.incoming, 16, '+16'),
  ]) {
    testWidgets('an emergency exit fee shows what changed in the wallet: '
        '$shown', (tester) async {
      await _pump(
        tester,
        Transaction(
          walletTransaction: _walletTx(
            txId: 'exit-fee',
            amountSat: amount,
            direction: direction,
            labels: [
              Label.tx(
                id: 1,
                transactionId: 'exit-fee',
                label: LabelSystem.arkExitFee.label,
              ),
            ],
          ),
        ),
      );
      expect(find.text(shown), findsOneWidget);
    });
  }

  testWidgets('a failed swap keeps the sign of a real wallet debit', (
    tester,
  ) async {
    await _pump(
      tester,
      Transaction(
        swap: chainSwap(status: SwapStatus.failed),
        walletTransaction: _walletTx(txId: 'lockup', amountSat: 50000),
      ),
      walletScoped: true,
    );
    final amount = find.text('-50,000');
    expect(amount, findsOneWidget);
    expect(
      tester.widget<Text>(amount).style?.color,
      tester.element(amount).bull.textMuted,
    );
  });

  testWidgets('a refund still to come is not listed as refunded', (
    tester,
  ) async {
    final swap = (chainSwap(status: SwapStatus.refunded) as ChainSwap).copyWith(
      sendTxid: 'lockup',
      completionTime: DateTime.utc(2026),
    );
    await _pump(tester, Transaction(swap: swap));
    expect(find.text('In Progress'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Refunded')), findsNothing);

    await _pump(tester, Transaction(swap: swap.copyWith(refundTxid: 'refund')));
    expect(find.bySemanticsLabel(RegExp('Refunded')), findsOneWidget);
  });

  testWidgets('a wallet-scoped transfer without a leg retains negative sats', (
    tester,
  ) async {
    await _pump(
      tester,
      Transaction(
        swap: chainSwap(status: SwapStatus.completed, amount: -50000),
      ),
      walletScoped: true,
    );
    expect(find.text('-50,000'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('a wallet amount uses one line at $scale×', (tester) async {
      tester.view.physicalSize = const Size(300, 750);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        Transaction(
          walletTransaction: _walletTx(
            txId: 'long-amount',
            amountSat: 2100000000000000,
          ),
        ),
        walletScoped: true,
        textScale: scale,
      );
      final amount = find.text('-2,100,000,000,000,000');
      final title = find.text('Sent');
      expect(tester.getSize(amount).height, tester.getSize(title).height);
      if (scale == 2) {
        expect(
          tester.getTopLeft(amount).dy,
          greaterThan(tester.getBottomLeft(title).dy),
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a long wallet label is one line with an ellipsis', (
    tester,
  ) async {
    const label = 'A long payment label with enough words to wrap';
    await _pump(
      tester,
      Transaction(
        walletTransaction: _walletTx(
          txId: 'label',
          amountSat: 50000,
          labels: [Label.tx(id: 1, transactionId: 'label', label: label)],
        ),
      ),
      walletScoped: true,
    );
    final text = tester.widget<Text>(find.text(label));
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
  });

  Order exchangeOrder(
    OrderType type,
    OrderStatus status, {
    bool settled = false,
    String? payoutCurrency,
  }) => Order.generic(
    orderId: 'order',
    orderType: type,
    orderTypeName: 'Order',
    message: OrderMessage(code: '', message: ''),
    orderNumber: 1,
    payinAmount: type == OrderType.sell ? .001 : 100,
    payinCurrency: type == OrderType.sell ? 'BTC' : 'USD',
    payoutAmount: type == OrderType.buy || payoutCurrency == 'BTC' ? .001 : 125,
    payoutCurrency: payoutCurrency ?? (type == OrderType.buy ? 'BTC' : 'CAD'),
    payinMethod: OrderPaymentMethod.eTransfer,
    payoutMethod: OrderPaymentMethod.cadBalance,
    orderStatus: status,
    payinStatus: settled
        ? OrderPayinStatus.completed
        : OrderPayinStatus.notStarted,
    payoutStatus: settled
        ? OrderPayoutStatus.completed
        : OrderPayoutStatus.notStarted,
    createdAt: DateTime.utc(2026),
    isTestnet: true,
  );

  for (final (type, title) in [
    (OrderType.buy, 'Buy Bitcoin'),
    (OrderType.sell, 'Sell Bitcoin'),
  ]) {
    testWidgets('a pending ${type.name} uses the order type as its title', (
      tester,
    ) async {
      await _pump(
        tester,
        Transaction(order: exchangeOrder(type, OrderStatus.inProgress)),
        walletScoped: false,
      );
      expect(find.text(title), findsOneWidget);
    });
  }

  for (final status in [
    OrderStatus.canceled,
    OrderStatus.expired,
    OrderStatus.orderExpired,
  ]) {
    testWidgets('an unsettled ${status.name} order has no amount sign', (
      tester,
    ) async {
      await _pump(
        tester,
        Transaction(order: exchangeOrder(OrderType.sell, status)),
        walletScoped: false,
      );
      expect(find.text('100,000'), findsOneWidget);
    });
  }

  testWidgets('a settled Sell USDT shows a positive fiat payout', (
    tester,
  ) async {
    await _pump(
      tester,
      Transaction(
        order: exchangeOrder(
          OrderType.sellUsdt,
          OrderStatus.completed,
          settled: true,
        ),
      ),
      walletScoped: false,
    );
    expect(find.text('+125.00 CAD'), findsOneWidget);
  });

  for (final (currency, amount) in [
    ('BTC', '+100,000'),
    ('CAD', '+125.00 CAD'),
  ]) {
    testWidgets('a balance adjustment credits $currency', (tester) async {
      await _pump(
        tester,
        Transaction(
          order: exchangeOrder(
            OrderType.balanceAdjustment,
            OrderStatus.completed,
            settled: true,
            payoutCurrency: currency,
          ),
        ),
        walletScoped: false,
      );
      expect(find.text(amount), findsOneWidget);
    });
  }

  testWidgets('unscoped wallet amounts take their sign from direction', (
    tester,
  ) async {
    for (final (direction, magnitude, visible) in [
      (WalletTransactionDirection.outgoing, 75000, '-75,000'),
      (WalletTransactionDirection.incoming, -75000, '+75,000'),
    ]) {
      await _pump(
        tester,
        Transaction(
          walletTransaction: _walletTx(
            txId: direction.name,
            amountSat: magnitude,
            direction: direction,
          ),
        ),
        walletScoped: false,
      );
      await tester.pumpAndSettle();
      expect(find.text(visible), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);
    }
  });

  Transaction mappedPayment(
    Network network, {
    required bool incoming,
    bool toSelf = false,
  }) => Transaction(
    walletTransaction: WalletTransactionMapper.toEntity(
      WalletTransactionModel(
        txId: 'payment',
        isIncoming: incoming,
        isToSelf: toSelf,
        amountSat: 75000,
        feeSat: 100,
        vsize: 150,
        inputs: const [],
        outputs: const [],
        network: network,
        isRbf: false,
      ),
      walletId: 'w1',
      inputs: const [],
      outputs: const [],
      isRbf: false,
    ),
  );

  for (final network in <Network>[
    BitcoinNetwork.mainnet,
    LiquidNetwork.mainnet,
  ]) {
    for (final (label, incoming, toSelf) in [
      ('incoming', true, false),
      ('outgoing', false, false),
      ('self-send', false, true),
    ]) {
      testWidgets('wallet $network $label uses direction for sign and color', (
        tester,
      ) async {
        final tx = mappedPayment(network, incoming: incoming, toSelf: toSelf);
        expect(tx.walletListAmountSat, 75000);
        await _pump(tester, tx);

        final amount = find.textContaining('75,000');
        expect(amount, findsOneWidget);
        final text = tester.widget<Text>(amount);
        final sign = NumberFormat.decimalPattern('en').symbols;
        expect(
          text.data,
          '${incoming ? sign.PLUS_SIGN : sign.MINUS_SIGN}75,000',
        );
        final colors = tester.element(amount).bull;
        expect(text.style?.color, incoming ? colors.success : colors.text);
      });
    }
  }

  testWidgets('unscoped History uses the shared row', (tester) async {
    await _pump(
      tester,
      mappedPayment(BitcoinNetwork.mainnet, incoming: false),
      walletScoped: false,
    );
    expect(find.byType(TransactionHistoryRow), findsOneWidget);
    expect(find.text('-75,000'), findsOneWidget);
  });

  final swap = Swap.chain(
    id: 'swap-fixture',
    keyIndex: 0,
    type: SwapType.bitcoinToLiquid,
    status: SwapStatus.completed,
    network: BitcoinNetwork.mainnet,
    creationTime: DateTime.utc(2026),
    sendWalletId: 'swap-wallet',
    paymentAddress: 'lockup-fixture',
    paymentAmount: 1000,
  );
  final payjoin = PayjoinReceiverSession(
    id: '0123456789abcdef',
    payjoinUri: 'bitcoin:fixture',
    status: PayjoinStatus.completed,
    walletId: 'w1',
    network: BitcoinNetwork.mainnet,
    createdAt: DateTime.utc(2026),
    expiresAt: DateTime.utc(2026, 1, 2),
    amount: Sats.fromInt(1000),
    transactionId: 'payjoin-tx',
  );
  final exchangeSwap = orderSwap();
  final funding = Order.funding(
    orderId: 'funding-fixture',
    orderType: OrderType.funding,
    message: OrderMessage(code: '', message: ''),
    orderNumber: 4,
    payinAmount: 100,
    payinCurrency: 'CAD',
    payoutAmount: 100,
    payoutCurrency: 'CAD',
    payinMethod: OrderPaymentMethod.eTransfer,
    payoutMethod: OrderPaymentMethod.cadBalance,
    orderStatus: OrderStatus.completed,
    payinStatus: OrderPayinStatus.completed,
    payoutStatus: OrderPayoutStatus.completed,
    createdAt: DateTime.utc(2026),
    isTestnet: true,
  );
  for (final (label, transaction, expectedRoute, path, query) in [
    (
      'swap only',
      Transaction(swap: swap),
      TransactionsRoute.swapTransactionDetails,
      {'swapId': swap.id},
      {'walletId': 'swap-wallet'},
    ),
    (
      'swap with a wallet transaction',
      Transaction(
        swap: swap,
        walletTransaction: _walletTx(txId: 'lockup', amountSat: 1000),
      ),
      TransactionsRoute.transactionDetails,
      {'txId': 'lockup'},
      {'walletId': 'w1'},
    ),
    (
      'Exchange swap with a wallet transaction',
      Transaction(
        orderSwap: exchangeSwap,
        walletTransaction: _walletTx(txId: 'payin', amountSat: 1000),
      ),
      TransactionsRoute.orderSwapTransactionDetails,
      {'localId': exchangeSwap.localId},
      <String, String>{},
    ),
    (
      'Exchange order only',
      Transaction(order: funding),
      TransactionsRoute.orderTransactionDetails,
      {'orderId': funding.orderId},
      <String, String>{},
    ),
    (
      'payjoin with a wallet transaction',
      Transaction(
        payjoin: payjoin,
        walletTransaction: _walletTx(txId: 'payjoin-tx', amountSat: 1000),
      ),
      TransactionsRoute.transactionDetails,
      {'txId': 'payjoin-tx'},
      {'walletId': 'w1'},
    ),
    (
      'payjoin only',
      Transaction(payjoin: payjoin),
      TransactionsRoute.payjoinTransactionDetails,
      {'payjoinId': payjoin.id},
      <String, String>{},
    ),
  ]) {
    testWidgets('$label opens its typed route on the details', (tester) async {
      GoRouterState? destination;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: TransactionHistoryEntry(
                transaction,
                onDetailsClosed: () {},
                walletScoped: true,
              ),
            ),
          ),
          for (final route in [
            TransactionsRoute.transactionDetails,
            TransactionsRoute.swapTransactionDetails,
            TransactionsRoute.payjoinTransactionDetails,
            TransactionsRoute.orderSwapTransactionDetails,
            TransactionsRoute.orderTransactionDetails,
          ])
            GoRoute(
              name: route.name,
              path: route.path,
              builder: (_, state) {
                destination = state;
                return const Scaffold();
              },
            ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [BitcoinPriceFixture.prices()],
          child: MaterialApp.router(
            routerConfig: router,
            theme: AppTheme.themeData(AppThemeType.light),
            localizationsDelegates: const [
              ...TransactionsLocalizations.localizationsDelegates,
              TransactionsLocalizations.delegate,
              bullUiLocalizationsDelegate,
            ],
            supportedLocales: TransactionsLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TransactionHistoryEntry));
      await tester.pumpAndSettle();
      expect(destination?.name, expectedRoute.name);
      expect(destination?.pathParameters, path);
      expect(destination?.uri.queryParameters, {
        ...query,
        'view': 'details',
        'fromHistory': 'true',
      });
      // The details render what the row already holds while they load.
      expect(destination?.extra, transaction);
    });
  }

  testWidgets('a payjoin keeps its own amount in a wallet list', (
    tester,
  ) async {
    final payjoin = PayjoinSenderSession(
      status: PayjoinStatus.completed,
      uri: 'bitcoin:bc1qsender?pj=https://payjo.in',
      network: BitcoinNetwork.mainnet,
      walletId: 'w1',
      originalTransactionId: 'orig',
      amount: Sats.fromInt(50000),
      createdAt: DateTime(2026),
      expiresAt: DateTime(2026, 1, 1, 0, 5),
      transactionId: 'tx',
    );
    await _pump(
      tester,
      Transaction(
        walletTransaction: _walletTx(txId: 'tx', amountSat: 49000),
        payjoin: payjoin,
      ),
    );

    expect(find.textContaining('50,000'), findsOneWidget);
    expect(find.textContaining('49,000'), findsNothing);
  });

  testWidgets('a swap claim shows what its wallet received', (tester) async {
    final swap = Swap.chain(
      id: 'chain',
      keyIndex: 0,
      type: SwapType.bitcoinToLiquid,
      status: SwapStatus.completed,
      network: BitcoinNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'w0',
      paymentAddress: 'bc1qlockup',
      paymentAmount: 50000,
      sendTxid: 'lockup',
      receiveWalletId: 'w1',
      receiveTxid: 'claim',
    );
    await _pump(
      tester,
      Transaction(
        walletTransaction: _walletTx(
          txId: 'claim',
          amountSat: 49500,
          direction: WalletTransactionDirection.incoming,
        ),
        swap: swap,
      ),
    );

    expect(find.text('+49,500'), findsOneWidget);
    expect(find.text('Received'), findsOneWidget);
  });

  for (final walletScoped in [true, false]) {
    testWidgets('a Bitcoin amount has no unit and its fiat value under it '
        '(walletScoped: $walletScoped)', (tester) async {
      await _pump(
        tester,
        Transaction(
          walletTransaction: _walletTx(txId: 'fiat', amountSat: 50000),
        ),
        walletScoped: walletScoped,
      );

      final amount = find.text('-50,000');
      final fiat = find.text('50.00');
      expect(amount, findsOneWidget);
      expect(fiat, findsOneWidget);
      expect(find.textContaining('sats'), findsNothing);
      expect(find.textContaining('CAD'), findsNothing);
      expect(
        tester.getTopLeft(fiat).dy,
        greaterThan(tester.getBottomLeft(amount).dy),
      );
    });
  }

  testWidgets('hiding amounts masks the fiat line with the amount', (
    tester,
  ) async {
    await _pump(
      tester,
      Transaction(walletTransaction: _walletTx(txId: 'hide', amountSat: 50000)),
      hideAmounts: true,
    );

    expect(find.textContaining('50,000'), findsNothing);
    expect(find.textContaining('50.00'), findsNothing);
  });

  testWidgets('a fiat order amount has no second fiat line', (tester) async {
    await _pump(
      tester,
      Transaction(
        order: exchangeOrder(
          OrderType.sellUsdt,
          OrderStatus.completed,
          settled: true,
        ),
      ),
      walletScoped: false,
    );

    expect(find.text('+125.00 CAD'), findsOneWidget);
    expect(find.text('125.00'), findsNothing);
  });
}
