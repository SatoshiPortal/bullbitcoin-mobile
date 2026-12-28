import 'package:bull_payjoin/bull_payjoin.dart' show PayjoinStatus;
import 'package:exchange/exchange.dart';
import 'package:flutter/widgets.dart';
import 'package:transactions/payment_status.dart' show ExchangeOrderStage;
import 'package:transactions/src/presentation/transaction_details_model.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:transactions/src/transaction_ui_actions.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionDetailsAction;

/// What the user can do about a buy, sell or pay order at [stage]. Null when it
/// only has to run its course.
TransactionDetailsAction? exchangeOrderAction(
  BuildContext context,
  TransactionDetailsModel model, {
  required ExchangeOrderStage? stage,
  required TransactionUiActions actions,
}) {
  final order = model.transaction?.order;
  if (order == null) return null;
  switch (stage) {
    case ExchangeOrderStage.inBatch:
      return model.payment.canWithdrawInstantly
          ? (
              kind: .instantWithdrawal,
              onPressed: () =>
                  actions.withdrawInstantly(context, order.orderId),
            )
          : null;
    case ExchangeOrderStage.sent:
      final payin = model.state.walletTransaction;
      // A Payjoin is not this wallet's alone to replace; a failed one is.
      final alone = switch (model.transaction?.displayPayjoinStatus) {
        null || PayjoinStatus.aborted => true,
        _ => false,
      };
      return payin != null && alone && model.canSpeedUp
          ? (
              kind: .accelerate,
              onPressed: () =>
                  actions.accelerateWalletTransaction(context, payin),
            )
          : null;
    case ExchangeOrderStage.done:
      return viewReceiptAction(context, order, actions);
    case ExchangeOrderStage.unconfirmed ||
        ExchangeOrderStage.awaitingPayment ||
        ExchangeOrderStage.awaitingClaim ||
        ExchangeOrderStage.payoutDelayed ||
        ExchangeOrderStage.payoutFailed ||
        ExchangeOrderStage.paymentFailed ||
        ExchangeOrderStage.expired ||
        ExchangeOrderStage.cancelled:
      return askAboutOrderAction(context, order, actions);
    case null ||
        ExchangeOrderStage.buying ||
        ExchangeOrderStage.preparing ||
        ExchangeOrderStage.sendingLightning ||
        ExchangeOrderStage.sending ||
        ExchangeOrderStage.payjoinSetup ||
        ExchangeOrderStage.payjoinReady ||
        ExchangeOrderStage.payjoinPaused ||
        ExchangeOrderStage.payjoinExpired ||
        ExchangeOrderStage.payjoinFailed ||
        ExchangeOrderStage.payingOut:
      return null;
  }
}

/// Opens the receipt of a SINPE Móvil payment, the only payout with one.
TransactionDetailsAction? viewReceiptAction(
  BuildContext context,
  Order order,
  TransactionUiActions actions,
) =>
    order is FiatPaymentOrder &&
        order.payoutMethod == OrderPaymentMethod.sinpe &&
        order.payoutCurrency == 'CRC'
    ? (kind: .viewReceipt, onPressed: () => actions.showReceipt(context, order))
    : null;

/// Opens the support chat about [order], where the host has one.
TransactionDetailsAction? askAboutOrderAction(
  BuildContext context,
  Order order,
  TransactionUiActions actions,
) {
  final ask = actions.askAboutOrder;
  if (ask == null) return null;
  return (
    kind: .askAboutOrder,
    onPressed: () => ask(
      context,
      '${context.loc.transactionDetailLabelOrderNumber}: ${order.orderNumber}',
    ),
  );
}
