import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transactions/payment_status.dart';
import 'package:transactions/setup.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:transactions/src/domain/usecases/cancel_transaction_order_usecase.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/transaction_details_model.dart';
import 'package:transactions/src/widgets/exchange_order_action.dart';
import 'package:transactions_pages/transactions_pages.dart';

import '../presentation/animation_fixtures.dart';

final _now = DateTime.utc(2026, 1, 1, 12);

void main() {
  late List<String> calls;
  setUp(() => calls = []);

  TransactionUiActions actions() => TransactionUiActions(
    openExchange: (_) {},
    openWalletHome: (_) {},
    openReceive: (_) {},
    openBuy: (_) {},
    refreshWallets: (_) async {},
    accelerateOrder: (_, _) => const SizedBox.shrink(),
    withdrawInstantly: (_, orderId) => calls.add('withdraw $orderId'),
    showReceipt: (_, order) => calls.add('receipt ${order.orderId}'),
    claimVoucher: (_, order) async => calls.add('claim ${order.orderId}'),
    changePayout: (_, order) async => calls.add('change ${order.orderId}'),
    reviewOrder: (_, order) async => calls.add('review ${order.orderId}'),
    askAboutOrder: (_, draft) => calls.add('ask $draft'),
    accelerateWalletTransaction: (_, _) {},
    orderSwapUnderReview: (_) => const SizedBox.shrink(),
    addressViewer: (address, {required style, required color}) => Text(address),
  );

  Future<TransactionDetailsAction?> action(
    WidgetTester tester,
    Order order,
    ExchangeOrderStage stage, {
    TransactionDetailsState state = const TransactionDetailsState(),
    PayjoinSession? payjoin,
  }) async {
    TransactionDetailsAction? action;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates:
            TransactionsLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) {
            action = withClock(
              Clock.fixed(_now),
              () => exchangeOrderAction(
                context,
                TransactionDetailsModel(
                  state.copyWith(
                    transaction: Transaction(order: order, payjoin: payjoin),
                  ),
                ),
                stage: stage,
                actions: actions(),
              ),
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return action;
  }

  BuyOrder batched(DateTime leaves) =>
      buyOrder(payout: OrderPayoutStatus.scheduled)
          .copyWith(bitcoinAddress: 'bc1q', scheduledPayoutTime: leaves);

  testWidgets('a buy waiting for its batch can leave before it', (
    tester,
  ) async {
    final waiting = await action(
      tester,
      batched(_now.add(const Duration(hours: 1))),
      ExchangeOrderStage.inBatch,
    );
    expect(waiting?.kind, TransactionDetailsActionKind.instantWithdrawal);
    waiting?.onPressed?.call();
    expect(calls, ['withdraw buy']);

    expect(
      await action(tester, batched(_now), ExchangeOrderStage.inBatch),
      isNull,
    );
  });

  testWidgets('a Lightning voucher can be claimed until it expires', (
    tester,
  ) async {
    BuyOrder voucher(DateTime expiresAt) => buyOrder(
      payout: OrderPayoutStatus.awaitingClaim,
      method: OrderPaymentMethod.lnUrl,
    ).copyWith(lnUrl: 'LNURL1', lightningVoucherExpiresAt: expiresAt);
    final open = voucher(_now.add(const Duration(days: 1)));
    Future<TransactionDetailsActionKind?> kind(Order order) async =>
        (await action(tester, order, ExchangeOrderStage.awaitingClaim))?.kind;

    expect(await kind(open), TransactionDetailsActionKind.claim);
    expect(await kind(voucher(_now)), isNull);
    expect(await kind(open.copyWith(lnUrl: null)), isNull);
  });

  testWidgets('bought bitcoin can go elsewhere once Lightning did not work', (
    tester,
  ) async {
    BuyOrder lightning(OrderPayoutStatus payout, {bool? updatable = true}) =>
        buyOrder(payout: payout, method: OrderPaymentMethod.lnUrl).copyWith(
          lnUrl: 'LNURL1',
          lightningVoucherExpiresAt: _now,
          isPPBitcoinOutUpdatable: updatable,
        );
    Future<TransactionDetailsActionKind?> kind(
      Order order,
      ExchangeOrderStage stage,
    ) async => (await action(tester, order, stage))?.kind;
    const claim = ExchangeOrderStage.awaitingClaim;
    const failed = ExchangeOrderStage.payoutFailed;
    final expired = lightning(OrderPayoutStatus.awaitingClaim);
    final broken = lightning(OrderPayoutStatus.failed);

    expect(
      await kind(expired, claim),
      TransactionDetailsActionKind.payoutDestination,
    );
    expect(
      await kind(broken, failed),
      TransactionDetailsActionKind.payoutDestination,
    );
    // A payment that fails stays in progress on the exchange.
    final stuck = lightning(OrderPayoutStatus.inProgress);
    const sending = ExchangeOrderStage.sendingLightning;
    expect(
      await kind(stuck, sending),
      TransactionDetailsActionKind.payoutDestination,
    );
    expect(
      await kind(
        lightning(OrderPayoutStatus.inProgress, updatable: false),
        sending,
      ),
      isNull,
    );
    // Its own page offers it while the code works.
    expect(
      await kind(
        expired.copyWith(
          lightningVoucherExpiresAt: _now.add(const Duration(days: 1)),
        ),
        claim,
      ),
      TransactionDetailsActionKind.claim,
    );
    for (final updatable in [false, null]) {
      expect(
        await kind(
          lightning(OrderPayoutStatus.failed, updatable: updatable),
          failed,
        ),
        isNull,
      );
    }
    expect(
      await kind(
        broken.copyWith(payoutMethod: OrderPaymentMethod.bitcoin),
        failed,
      ),
      isNull,
    );
  });

  testWidgets('only a SINPE Móvil payment in colones has a receipt', (
    tester,
  ) async {
    final order = fiatOnlyPayOrder() as FiatPaymentOrder;
    final receipt = await action(tester, order, ExchangeOrderStage.done);
    expect(receipt?.kind, TransactionDetailsActionKind.viewReceipt);
    receipt?.onPressed?.call();
    expect(calls, ['receipt pay']);

    for (final other in [
      order.copyWith(payoutMethod: OrderPaymentMethod.ibanCrc),
      order.copyWith(payoutCurrency: 'USD'),
      buyOrder(),
      sellOrder(),
    ]) {
      expect(await action(tester, other, ExchangeOrderStage.done), isNull);
    }
  });

  final unpaidSell = sellOrder(payin: OrderPayinStatus.awaitingPayment);
  final unconfirmedBuy = buyOrder().copyWith(
    orderStatus: OrderStatus.awaitingConfirmation,
    payinStatus: OrderPayinStatus.notStarted,
  );

  testWidgets('an unpaid order opens the page it is confirmed or paid from', (
    tester,
  ) async {
    for (final (order, stage, kind) in [
      (
        unconfirmedBuy,
        ExchangeOrderStage.unconfirmed,
        TransactionDetailsActionKind.reviewOrder,
      ),
      (
        unpaidSell,
        ExchangeOrderStage.awaitingPayment,
        TransactionDetailsActionKind.reviewOrder,
      ),
      (
        sellOrder(
          payin: OrderPayinStatus.awaitingPayment,
          method: OrderPaymentMethod.lnInvoice,
        ),
        ExchangeOrderStage.awaitingPayment,
        TransactionDetailsActionKind.viewInvoice,
      ),
    ]) {
      expect((await action(tester, order, stage))?.kind, kind);
    }
    expect(
      await action(
        tester,
        unconfirmedBuy.copyWith(payinMethod: OrderPaymentMethod.eTransfer),
        ExchangeOrderStage.unconfirmed,
      ),
      isNull,
    );
  });

  testWidgets('an expired order offers a new price, then only its cancel', (
    tester,
  ) async {
    final expired = [
      unconfirmedBuy.copyWith(orderStatus: OrderStatus.expired),
      (unpaidSell as SellOrder).copyWith(orderStatus: OrderStatus.expired),
    ];
    for (final order in expired) {
      Future<TransactionDetailsActionKind?> kind(
        TransactionDetailsState state,
      ) async => (await action(
        tester,
        order,
        ExchangeOrderStage.expired,
        state: state,
      ))?.kind;
      expect(
        await kind(const TransactionDetailsState()),
        TransactionDetailsActionKind.refreshRate,
      );
      expect(
        await kind(const TransactionDetailsState(isOrderActionRunning: true)),
        TransactionDetailsActionKind.refreshingRate,
      );
      expect(
        await kind(
          const TransactionDetailsState(
            failure: TransactionOrderNotRefreshableFailure(),
          ),
        ),
        TransactionDetailsActionKind.cancelOrder,
      );
    }
  });

  testWidgets('no other stage offers an action for a sale', (tester) async {
    const actionable = {
      ExchangeOrderStage.unconfirmed,
      ExchangeOrderStage.awaitingPayment,
      ExchangeOrderStage.expired,
    };
    for (final stage in ExchangeOrderStage.values) {
      expect(
        await action(tester, unpaidSell, stage),
        actionable.contains(stage) ? isNotNull : isNull,
        reason: stage.name,
      );
    }
  });

  testWidgets('a sale whose payjoin holds the bitcoin gets no new price', (
    tester,
  ) async {
    final expired = (unpaidSell as SellOrder).copyWith(
      orderStatus: OrderStatus.expired,
    );
    expect(
      await action(
        tester,
        expired,
        ExchangeOrderStage.expired,
        payjoin: senderSession(PayjoinStatus.requested),
      ),
      isNull,
    );
  });

  testWidgets('a sale this app already sends is not offered for review', (
    tester,
  ) async {
    expect(
      await action(
        tester,
        unpaidSell,
        ExchangeOrderStage.awaitingPayment,
        payjoin: senderSession(PayjoinStatus.requested),
      ),
      isNull,
    );
  });

  test('only an order nothing was paid for can be cancelled', () {
    expect(canCancelOrder(unpaidSell), isTrue);
    expect(canCancelOrder(unconfirmedBuy), isTrue);
    expect(canCancelOrder(sellOrder()), isFalse);
    expect(canCancelOrder(buyOrder()), isFalse);
    expect(
      canCancelOrder(
        (unpaidSell as SellOrder).copyWith(orderStatus: OrderStatus.canceled),
      ),
      isFalse,
    );
  });
}
