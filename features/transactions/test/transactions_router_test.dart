import 'package:transactions_pages/transactions_pages.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, BitcoinUnit, Ok, Result;
import 'package:swaps/swaps.dart';
import 'package:transactions/routes.dart'
    show
        TransactionDetailsTab,
        TransactionDetailsTarget,
        TransactionsNavigation,
        TransactionsRoute;
import 'package:transactions/setup.dart' show TransactionUiActions;
import 'package:transactions/src/transactions_router.dart';
import 'package:transactions/testing.dart';

import 'presentation/animation_fixtures.dart';

/// Records what the route asks of the details cubit; never loads anything, so
/// whatever the screen shows came from the route itself.
class _FakeDetailsCubit extends Cubit<TransactionDetailsState>
    implements TransactionDetailsCubit {
  _FakeDetailsCubit() : super(const TransactionDetailsState());

  final shown = <Transaction>[];
  final loads = <String>[];
  final wallets = <String?>[];

  @override
  void showTransaction(Transaction transaction, {String? walletId}) {
    shown.add(transaction);
    wallets.add(walletId);
    emit(state.copyWith(transaction: transaction));
  }

  @override
  void showOrder(Order order) =>
      emit(state.copyWith(transaction: Transaction(order: order)));

  @override
  Future<void> initByOrderId(String orderId) async {}

  void resolveRefund(ChainSwap swap, {WalletTransaction? receipt}) => emit(
    state.copyWith(
      transaction: Transaction(swap: swap),
      swapRefundTransaction: receipt,
    ),
  );

  @override
  Future<void> initByWalletTxId(
    String txId, {
    required String walletId,
  }) async => loads.add('wallet:$txId:$walletId');

  @override
  Future<void> initBySwapId(String swapId, {required String walletId}) async =>
      loads.add('swap:$swapId');

  @override
  Future<Result<bool, TransactionFailure>>
  canBroadcastPayjoinOriginalTx() async => const Ok(false);

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStatusCubit extends Cubit<TransactionStatusState>
    implements TransactionStatusCubit {
  _FakeStatusCubit()
    : super(const TransactionStatusState(animationsEnabled: true));

  @override
  void observeSettlement(TransactionSettlementTarget? target) {}

  @override
  Future<void> loadPreference() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _actions = TransactionUiActions(
  openExchange: (_) {},
  openWalletHome: (_) {},
  openReceive: (_) {},
  openBuy: (_) {},
  refreshWallets: (_) async {},
  accelerateOrder: (_, _) => const SizedBox.shrink(),
  withdrawInstantly: (_, _) {},
  showReceipt: (_, _) {},
  claimVoucher: (_, _) async {},
  changePayout: (_, _) async {},
  reviewOrder: (_, _) async {},
  accelerateWalletTransaction: (_, _) {},
  orderSwapUnderReview: (_) => const SizedBox.shrink(),
  addressViewer: (address, {required style, required color}) =>
      Text(address, style: style.copyWith(color: color)),
);

void main() {
  late _FakeDetailsCubit details;

  final sent = Transaction(walletTransaction: walletTx('tx'));
  final swap = Transaction(
    swap: Swap.chain(
      id: 'chain',
      keyIndex: 0,
      type: SwapType.bitcoinToLiquid,
      status: SwapStatus.completed,
      network: BitcoinNetwork.testnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'wallet',
      paymentAddress: 'address',
      paymentAmount: 1000,
    ),
  );

  /// Opens the real detail routes from a screen whose button runs [open].
  Future<void> pump(
    WidgetTester tester,
    void Function(BuildContext context) open,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    details = _FakeDetailsCubit();
    final locator = GetIt.asNewInstance()
      ..registerFactory<TransactionDetailsCubit>(() => details)
      ..registerFactory<TransactionStatusCubit>(_FakeStatusCubit.new);
    final routes = TransactionsRouter(
      locator,
      _actions,
      (walletId, {required isActive}) async {},
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => open(context),
              child: const Text('open'),
            ),
          ),
        ),
        ...routes.transactionDetailsRoutes,
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.themeData(AppThemeType.light),
        builder: (_, child) => MultiBlocProvider(
          providers: [
            BitcoinPriceFixture.prices(currency: 'USD', bitcoinPrice: 60400),
          ],
          child: BullAmountScope(
            snapshot: const BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: false,
              isReady: true,
            ),
            writeUnit: (_) async => false,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
        localizationsDelegates: const [
          ...TransactionsLocalizations.localizationsDelegates,
          TransactionsLocalizations.delegate,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: TransactionsLocalizations.supportedLocales,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('the real status route shows a compact signed amount and fiat', (
    tester,
  ) async {
    final confirmed = Transaction(
      walletTransaction: walletTx('tx', confirmed: true),
    );
    await pump(tester, (context) {
      if (TransactionDetailsTarget.of(confirmed) case final target?) {
        TransactionsNavigation.openDetails(
          context,
          target,
          view: TransactionDetailsTab.status,
        );
      }
    });
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();

    expect(find.text('PAYMENT CONFIRMED'), findsOneWidget);
    expect(find.text('1,000'), findsOneWidget);
    expect(find.textContaining('0.60 USD', findRichText: true), findsOneWidget);
    expect(
      tester.widget<BullAmountHero>(find.byType(BullAmountHero)).compact,
      isTrue,
    );
    final actions = tester.widget<BullActionStack>(
      find.byType(BullActionStack),
    );
    expect(actions.primary.label, 'Details');
    expect(actions.secondary, isEmpty);
  });

  testWidgets('Status shows only the matched refund credit, once received', (
    tester,
  ) async {
    final pendingRefund = (swap.swap as ChainSwap).copyWith(
      status: SwapStatus.refundable,
      receiveWalletId: 'destination',
      sendTxid: 'lockup',
    );
    await pump(tester, (context) {
      final target = TransactionDetailsTarget.of(
        Transaction(swap: pendingRefund),
      );
      if (target != null) {
        TransactionsNavigation.openDetails(context, target);
      }
    });
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('Refund in progress'), findsOneWidget);
    expect(find.byType(BullAmountHero), findsNothing);

    final refunded = pendingRefund.copyWith(
      status: SwapStatus.refunded,
      refundTxid: 'refund-tx',
    );
    details.resolveRefund(refunded);
    await tester.pump();
    expect(find.text('Refunded'), findsOneWidget);
    expect(find.byType(BullAmountHero), findsNothing);

    details.resolveRefund(
      refunded,
      receipt: walletTx('refund-tx', incoming: true).copyWith(amountSat: 950),
    );
    await tester.pump();
    expect(find.text('950'), findsOneWidget);
    expect(find.text('1,000'), findsNothing);
    expect(find.textContaining('0.57 USD', findRichText: true), findsOneWidget);
  });

  for (final orderStatus in [
    OrderStatus.expired,
    OrderStatus.orderExpired,
    OrderStatus.failed,
  ]) {
    testWidgets('Status distinguishes unfunded buy $orderStatus', (
      tester,
    ) async {
      final order = buyOrder().copyWith(
        orderStatus: orderStatus,
        payinStatus: OrderPayinStatus.awaitingPayment,
        payoutStatus: OrderPayoutStatus.notStarted,
      );
      await pump(tester, (context) {
        TransactionsNavigation.openDetails(
          context,
          TransactionDetailsTarget.order(order),
        );
      });
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();

      final expired = order.isExpired();
      expect(
        find.text(expired ? 'ORDER EXPIRED' : 'PAYMENT FAILED'),
        findsOneWidget,
      );
      final amount = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
      expect(amount.amount, '100.00');
      expect(amount.unit, 'CAD');
      expect(amount.sign, BullAmountSign.none);
      expect(amount.muted, isTrue);
      final renderedAmount = find.text(amount.amount);
      expect(
        tester.widget<Text>(renderedAmount).style?.color,
        tester.element(renderedAmount).bull.textMuted,
      );
    });
  }

  testWidgets('an order from history enters through the transaction seed', (
    tester,
  ) async {
    final transaction = Transaction(order: fiatOnlyPayOrder());
    await pump(tester, (context) {
      if (TransactionDetailsTarget.of(transaction) case final target?) {
        TransactionsNavigation.openDetails(context, target, fromHistory: true);
      }
    });
    expect(details.shown, [transaction]);
  });

  for (final (label, transaction, load) in [
    ('wallet transaction', sent, 'wallet:tx:wallet'),
    ('swap', swap, 'swap:chain'),
  ]) {
    testWidgets('a $label from the history shows at once, then loads', (
      tester,
    ) async {
      await pump(tester, (context) {
        if (TransactionDetailsTarget.of(transaction) case final target?) {
          TransactionsNavigation.openDetails(
            context,
            target,
            view: TransactionDetailsTab.details,
          );
        }
      });
      expect(details.shown, [transaction]);
      // The wallet the load resolves is asked for at once too.
      expect(details.wallets, ['wallet']);
      expect(details.loads, [load]);
      // No load ran: the screen holds what the history passed.
      expect(details.state.transaction, transaction);
      expect(details.state.isLoading, isFalse);
    });
  }

  for (final (label, foreign) in [
    ('another transaction', Transaction(walletTransaction: walletTx('other'))),
    (
      'the same txid in another wallet',
      Transaction(walletTransaction: walletTx('tx', walletId: 'other')),
    ),
  ]) {
    testWidgets('$label passed along is never shown in its place', (
      tester,
    ) async {
      await pump(
        tester,
        (context) => context.pushNamed(
          TransactionsRoute.transactionDetails.name,
          pathParameters: {'txId': 'tx'},
          queryParameters: {
            'walletId': 'wallet',
            TransactionDetailsTab.queryParameter: 'details',
          },
          extra: foreign,
        ),
      );
      expect(details.shown, isEmpty);
      expect(details.loads, ['wallet:tx:wallet']);
      expect(details.state.isLoading, isTrue);
    });
  }
}
