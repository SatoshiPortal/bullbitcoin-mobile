import 'dart:async';

import 'package:bull_payjoin/bull_payjoin.dart'
    show PayjoinSenderSession, PayjoinStatus;
import 'package:bull_ui/bull_ui.dart'
    show BullConfirmSheet, BullExchangeWallet, BullSnackBar;
import 'package:exchange/exchange.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:primitives/primitives.dart' show Err, Ok;
import 'package:transactions/payment_status.dart'
    show ExchangeOrderStage, exchangeWalletOf;
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:transactions/src/domain/usecases/cancel_transaction_order_usecase.dart'
    show canCancelOrder;
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/transaction_details_model.dart';
import 'package:transactions/src/presentation/transaction_failure_l10n.dart';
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
  final transaction = model.transaction;
  final order = transaction?.order;
  if (transaction == null || order == null) return null;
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
      final alone = switch (transaction.displayPayjoinStatus) {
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
    case ExchangeOrderStage.unconfirmed || ExchangeOrderStage.awaitingPayment:
      return _canReview(transaction, order)
          ? _reviewAction(context, order, actions)
          : null;
    case ExchangeOrderStage.awaitingClaim:
      return claimVoucherAction(context, model, actions) ??
          changePayoutAction(context, model, actions);
    case ExchangeOrderStage.payoutFailed || ExchangeOrderStage.sendingLightning:
      return changePayoutAction(context, model, actions);
    case ExchangeOrderStage.expired:
      if (model.state.failure is TransactionOrderNotRefreshableFailure) {
        return cancelOrderAction(context, model);
      }
      return _canReview(transaction, order) && canCancelOrder(order)
          ? _refreshAction(context, model, actions)
          : null;
    case null ||
        ExchangeOrderStage.payoutDelayed ||
        ExchangeOrderStage.paymentFailed ||
        ExchangeOrderStage.cancelled ||
        ExchangeOrderStage.buying ||
        ExchangeOrderStage.preparing ||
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

/// Opens the page [order] is confirmed or paid from. The details load again on
/// the way back: the order may have moved.
TransactionDetailsAction _reviewAction(
  BuildContext context,
  Order order,
  TransactionUiActions actions,
) {
  return (
    // A Lightning order is only ever paid from another wallet.
    kind:
        order is! BuyOrder &&
            exchangeWalletOf(order.payinMethod) == BullExchangeWallet.lightning
        ? .viewInvoice
        : .reviewOrder,
    onPressed: () => unawaited(_review(context, order, actions)),
  );
}

/// Asks for a new price, then opens the same page with it.
TransactionDetailsAction _refreshAction(
  BuildContext context,
  TransactionDetailsModel model,
  TransactionUiActions actions,
) {
  if (model.state.isOrderActionRunning) {
    return (kind: .refreshingRate, onPressed: null);
  }
  return (
    kind: .refreshRate,
    onPressed: () async {
      final cubit = context.read<TransactionDetailsCubit>();
      final result = await cubit.refreshOrderPrice();
      if (!context.mounted) return;
      switch (result) {
        case Ok(:final value):
          await _review(context, value, actions);
        case Err(:final failure):
          _showActionFailure(context, failure);
        case null:
          return;
      }
    },
  );
}

Future<void> _review(
  BuildContext context,
  Order order,
  TransactionUiActions actions,
) async {
  final cubit = context.read<TransactionDetailsCubit>();
  await actions.reviewOrder(context, order);
  if (!cubit.isClosed) await cubit.refresh();
}

/// Opens the code a Lightning wallet claims the bitcoin with. The details load
/// again on the way back: it may have been claimed.
TransactionDetailsAction? claimVoucherAction(
  BuildContext context,
  TransactionDetailsModel model,
  TransactionUiActions actions,
) {
  final order = model.transaction?.order;
  if (order is! BuyOrder || !model.payment.canClaimVoucher) return null;
  return (
    kind: .claim,
    onPressed: () async {
      final cubit = context.read<TransactionDetailsCubit>();
      await actions.claimVoucher(context, order);
      if (!cubit.isClosed) await cubit.refresh();
    },
  );
}

/// Sends the bitcoin somewhere else, when its voucher expired or Lightning
/// failed. A voucher that can be claimed offers this from its own page.
TransactionDetailsAction? changePayoutAction(
  BuildContext context,
  TransactionDetailsModel model,
  TransactionUiActions actions,
) {
  final order = model.transaction?.order;
  if (order is! BuyOrder ||
      !order.canChangePayout ||
      model.payment.canClaimVoucher) {
    return null;
  }
  return (
    kind: .payoutDestination,
    onPressed: () async {
      final cubit = context.read<TransactionDetailsCubit>();
      await actions.changePayout(context, order);
      if (!cubit.isClosed) await cubit.refresh();
    },
  );
}

/// Whether the app can still take [order] through: a buy from a fiat balance,
/// or a sell or pay in bitcoin that it has not sent.
bool _canReview(Transaction transaction, Order order) =>
    !_isPaidFor(transaction) &&
    switch (order) {
      BuyOrder(:final payinMethod) => payinMethod.isBalance,
      SellOrder(:final payinMethod) || FiatPaymentOrder(:final payinMethod) =>
        exchangeWalletOf(payinMethod) != null,
      _ => false,
    };

/// Whether this app sent the bitcoin of a sell or pay, or left it to a payjoin
/// session. A buy's session only waits for its payout.
bool _isPaidFor(Transaction transaction) =>
    transaction.walletTransaction != null ||
    transaction.payjoin is PayjoinSenderSession;

/// Asks, then cancels an order nothing was paid for.
TransactionDetailsAction? cancelOrderAction(
  BuildContext context,
  TransactionDetailsModel model,
) {
  final transaction = model.transaction;
  final order = transaction?.order;
  if (transaction == null ||
      order == null ||
      _isPaidFor(transaction) ||
      !canCancelOrder(order)) {
    return null;
  }
  return (
    kind: .cancelOrder,
    onPressed: model.state.isOrderActionRunning
        ? null
        : () async {
            final loc = context.loc;
            final cubit = context.read<TransactionDetailsCubit>();
            final confirmed = await BullConfirmSheet.show(
              context: context,
              title: loc.paymentOrderCancelTitle,
              message: order is BuyOrder
                  ? loc.paymentOrderCancelBuyMessage
                  : loc.paymentOrderCancelPayinMessage,
              cancelLabel: loc.paymentOrderKeep,
              confirmLabel: loc.paymentOrderCancel,
            );
            if (!confirmed || cubit.isClosed) return;
            final result = await cubit.cancelOrder();
            if (result case Err(:final failure) when context.mounted) {
              _showActionFailure(context, failure);
            }
          },
  );
}

/// A refresh or cancel that failed this once, shown where it was tapped. One
/// that cannot be refreshed is explained on the page instead, for as long as
/// it shows.
void _showActionFailure(BuildContext context, TransactionFailure failure) {
  if (failure is TransactionOrderNotRefreshableFailure) return;
  BullSnackBar.show(context, message: failure.toTranslated(context));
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
