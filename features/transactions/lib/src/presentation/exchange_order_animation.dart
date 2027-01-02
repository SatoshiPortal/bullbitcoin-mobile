import 'package:bull_payjoin/bull_payjoin.dart'
    show PayjoinSenderSession, PayjoinStatus;
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart' show ConvertAmount;
import 'package:transactions/payment_status.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/transaction_payment_projection.dart';
import 'package:transactions/src/presentation/transaction_payment_animation.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionPaymentText,
        TransactionPaymentWord,
        TransactionsLocalizations;

/// A headline, the line on the payout under it, and the sentence that explains
/// both. A part with nothing true to say is left out.
typedef _Caption = ({
  String headline,
  TransactionPaymentText? line,
  TransactionPaymentText? details,
});

_Caption _caption(String headline, {String? line, String? details}) => (
  headline: headline,
  line: line == null ? null : TransactionPaymentText.text(line),
  details: details == null ? null : TransactionPaymentText.text(details),
);

/// The animation of a buy, sell or pay order, null for any other. It reads in
/// two parts: the user's own, done once they paid, and the payout. The order
/// decides where it stands; a Payjoin only names how its bitcoin is sent.
///
/// [paying] is set while this app confirms or pays the order, [payinSent] once
/// it broadcast the payin and [payjoinRequested] once a Payjoin session holds
/// it, all before the exchange reports them. [notRefreshable] is set once the
/// exchange had no new price for it.
TransactionPaymentAnimation? exchangeOrderAnimation(
  TransactionPaymentProjection payment,
  TransactionsLocalizations labels, {
  required bool paying,
  required bool payinSent,
  required bool payjoinRequested,
  required bool notRefreshable,
}) {
  final transaction = payment.transaction;
  final order = transaction?.order;
  if (transaction == null || order == null) return null;
  final session = _payjoin(transaction, requested: payjoinRequested);
  final onChain = transaction.walletTransaction != null;
  final status = order is BuyOrder
      ? buyOrderStatus(
          order,
          confirming: paying,
          received: onChain,
          payjoin: session,
        )
      : payinOrderStatus(
          order,
          paying: paying,
          payinSent:
              payinSent ||
              onChain ||
              switch (transaction.displayPayjoinStatus) {
                PayjoinStatus.completed || PayjoinStatus.aborted => true,
                _ => false,
              },
          payjoin: session,
        );
  if (status == null) return null;
  final caption = order is BuyOrder
      ? _buyCaption(
          order,
          status,
          labels,
          instant: payment.canWithdrawInstantly,
          voucherExpired: payment.isVoucherExpired,
        )
      : _payinCaption(order, status, labels);
  final buy = order is BuyOrder;
  return TransactionPaymentAnimation(
    network: BullPaymentNetwork.exchange,
    direction: buy
        ? BullPaymentDirection.incoming
        : BullPaymentDirection.outgoing,
    phase: status.phase,
    progress: status.progress([
      for (final (i, step) in status.steps.indexed)
        i == status.completed && status.phase == BullPaymentPhase.failed
            ? switch (status.stage) {
                ExchangeOrderStage.expired => labels.paymentOrderStepExpired,
                ExchangeOrderStage.cancelled =>
                  labels.paymentOrderStepCancelled,
                _ => labels.paymentStatusFailed,
              }
            : _step(step, labels),
    ]),
    orderStage: status.stage,
    status: TransactionPaymentText.text(caption.headline),
    statusLine: caption.line,
    explanation: notRefreshable && status.stage == ExchangeOrderStage.expired
        ? TransactionPaymentText.text(labels.paymentOrderNotRefreshable)
        : caption.details,
    title: TransactionPaymentText.word(
      buy
          ? TransactionPaymentWord.titleBuy
          : status.scene.kind == BullExchangeKind.sell
          ? TransactionPaymentWord.titleSell
          : TransactionPaymentWord.titlePay,
    ),
    payjoin: switch (status.payjoin) {
      ExchangeOrderPayjoin.none || ExchangeOrderPayjoin.failed => null,
      ExchangeOrderPayjoin.ready => BullPayjoinTag.ready,
      _ => BullPayjoinTag.arranging,
    },
    amountSat: buy
        ? _sats(order.payoutAmount, order.payoutCurrency)
        : _sats(order.payinAmount, order.payinCurrency),
    fiatAmount: buy
        ? _fiat(order.payinAmount, order.payinCurrency)
        : _fiat(order.payoutAmount, order.payoutCurrency),
    amountIsFunded: switch (status.stage) {
      ExchangeOrderStage.unconfirmed ||
      ExchangeOrderStage.awaitingPayment ||
      ExchangeOrderStage.paymentFailed ||
      ExchangeOrderStage.expired ||
      ExchangeOrderStage.cancelled => false,
      _ => true,
    },
  );
}

/// What this wallet knows of the order's Payjoin.
ExchangeOrderPayjoin _payjoin(
  Transaction transaction, {
  required bool requested,
}) {
  final session = transaction.payjoin;
  if (session == null) {
    return requested ? ExchangeOrderPayjoin.setup : ExchangeOrderPayjoin.none;
  }
  return switch (transaction.displayPayjoinStatus ?? session.status) {
    PayjoinStatus.completed => ExchangeOrderPayjoin.ready,
    PayjoinStatus.aborted => ExchangeOrderPayjoin.failed,
    PayjoinStatus.expired => ExchangeOrderPayjoin.expired,
    _
        when session is PayjoinSenderSession &&
            session.isOngoing &&
            session.spendFailure != null =>
      ExchangeOrderPayjoin.paused,
    PayjoinStatus.proposed => ExchangeOrderPayjoin.ready,
    PayjoinStatus.started ||
    PayjoinStatus.requested => ExchangeOrderPayjoin.setup,
  };
}

String _step(ExchangeOrderStep step, TransactionsLocalizations labels) =>
    switch (step) {
      ExchangeOrderStep.bought => labels.paymentStepBought,
      ExchangeOrderStep.paying => labels.paymentStepPaying,
      ExchangeOrderStep.sending ||
      ExchangeOrderStep.sendingPayout => labels.paymentStatusSending,
      ExchangeOrderStep.sent ||
      ExchangeOrderStep.bitcoinSent => labels.paymentStatusSent,
      ExchangeOrderStep.received ||
      ExchangeOrderStep.bitcoinReceived => labels.paymentStepReceived,
      ExchangeOrderStep.payjoinSetup => labels.paymentStatusPayjoinSetup,
      ExchangeOrderStep.payjoinReady => labels.paymentStatusPayjoinReady,
      ExchangeOrderStep.payjoinPaused => labels.paymentStatusPaused,
      ExchangeOrderStep.payjoinFailed => labels.paymentStatusPayjoinFailed,
      ExchangeOrderStep.preparing => labels.paymentStepPreparing,
      ExchangeOrderStep.inBatch => labels.paymentStepInBatch,
      ExchangeOrderStep.awaitingClaim => labels.coreSwapsStatusAwaitingClaim,
      ExchangeOrderStep.confirmed => labels.paymentStatusConfirmed,
      ExchangeOrderStep.payingOut => labels.paymentStatusPayoutInProgress,
      ExchangeOrderStep.credited => labels.paymentStepInYourBalance,
      ExchangeOrderStep.paidOut => labels.paymentStatusBuyPayoutSent,
    };

_Caption _buyCaption(
  BuyOrder order,
  ExchangeOrderStatus status,
  TransactionsLocalizations labels, {
  required bool instant,
  required bool voucherExpired,
}) {
  final lightning = status.scene.wallet == BullExchangeWallet.lightning;
  _Caption payingOut(String details) => _caption(
    labels.paymentOrderBought,
    line: labels.paymentStatusPayoutInProgress,
    details: details,
  );
  switch (status.stage) {
    case ExchangeOrderStage.unconfirmed:
      return _caption(
        labels.coreSwapsStatusAwaitingConfirmation,
        details: labels.paymentOrderUnconfirmedDetails,
      );
    case ExchangeOrderStage.inBatch:
      final time = order.scheduledPayoutTime;
      return (
        headline: labels.paymentOrderBought,
        line: time == null
            ? TransactionPaymentText.text(labels.paymentStatusPayoutInProgress)
            : TransactionPaymentText.scheduled(time),
        details: TransactionPaymentText.text(
          instant
              ? labels.paymentOrderInBatchInstantDetails
              : labels.paymentOrderInBatchDetails,
        ),
      );
    case ExchangeOrderStage.preparing:
      return payingOut(labels.paymentOrderPreparingDetails);
    case ExchangeOrderStage.sendingLightning:
      return payingOut(
        order.canChangePayout
            ? labels.paymentOrderLightningNotSentChange
            : labels.paymentOrderSendingLightning,
      );
    case ExchangeOrderStage.awaitingClaim:
      return _caption(
        labels.paymentOrderBought,
        line: labels.coreSwapsStatusAwaitingClaim,
        details: voucherExpired
            ? order.canChangePayout
                  ? labels.paymentOrderVoucherExpiredChange
                  : labels.paymentOrderVoucherExpiredDetails
            : labels.paymentOrderAwaitingClaimDetails,
      );
    case ExchangeOrderStage.payjoinSetup:
      return payingOut(labels.paymentOrderBuyPayjoinSetup);
    case ExchangeOrderStage.payjoinReady:
      return payingOut(labels.paymentOrderPayjoinReady);
    case ExchangeOrderStage.payjoinFailed:
      return payingOut(labels.paymentOrderPayjoinFailed);
    case ExchangeOrderStage.done when lightning:
      // Only a claimed voucher is known to be in the user's own wallet.
      final claimed = order.payoutMethod == OrderPaymentMethod.lnUrl;
      return _caption(
        labels.paymentOrderBought,
        line: claimed
            ? labels.paymentOrderBitcoinReceived
            : labels.paymentOrderBitcoinSent,
        details: claimed ? labels.paymentOrderBitcoinReceivedDetails : null,
      );
    case ExchangeOrderStage.done:
      final network = _network(status, labels);
      return _caption(
        labels.paymentOrderBought,
        line: labels.paymentOrderBitcoinSent,
        // The exchange completes a payout once the network confirmed it.
        details: order.isPayoutCompleted
            ? labels.paymentStatusPaymentReceivedDetails(network)
            : status.payjoin == ExchangeOrderPayjoin.failed
            ? labels.paymentOrderPayjoinFailedSent(network)
            : labels.paymentOrderBitcoinSentDetails(network),
      );
    case ExchangeOrderStage.payoutFailed:
      return _caption(
        labels.paymentOrderPayoutFailed,
        details: lightning
            ? order.canChangePayout
                  ? labels.paymentOrderLightningPayoutFailedChange
                  : labels.paymentOrderLightningPayoutFailedDetails
            : labels.paymentOrderBuyPayoutFailedDetails,
      );
    case ExchangeOrderStage.paymentFailed:
      return _caption(labels.paymentStatusPaymentFailed);
    case ExchangeOrderStage.expired:
      return _caption(
        labels.paymentOrderExpired,
        details: labels.paymentOrderBuyExpiredDetails,
      );
    case ExchangeOrderStage.cancelled:
      return _caption(labels.paymentOrderCancelled);
    case ExchangeOrderStage.buying ||
        ExchangeOrderStage.awaitingPayment ||
        ExchangeOrderStage.sending ||
        ExchangeOrderStage.payjoinPaused ||
        ExchangeOrderStage.payjoinExpired ||
        ExchangeOrderStage.sent ||
        ExchangeOrderStage.payingOut ||
        ExchangeOrderStage.payoutDelayed:
      return _caption(
        labels.paymentOrderBuying,
        details: labels.paymentOrderBuyingDetails,
      );
  }
}

_Caption _payinCaption(
  Order order,
  ExchangeOrderStatus status,
  TransactionsLocalizations labels,
) {
  // A pay can come from a fiat balance: nothing is said of bitcoin then.
  final wallet = status.scene.wallet;
  final credits = order.isBalancePayout;
  final rail = _rail(order.payoutMethod);
  final paid = status.scene.kind == BullExchangeKind.sell
      ? labels.paymentOrderSold
      : labels.paymentStatusPaymentSent;
  final sending = wallet == null
      ? labels.paymentStatusSendingPayment
      : labels.paymentOrderSending;
  switch (status.stage) {
    case ExchangeOrderStage.awaitingPayment:
      return _caption(
        labels.coreSwapsStatusAwaitingPayment,
        details: wallet == null
            ? null
            : labels.paymentOrderAwaitingPaymentDetails,
      );
    case ExchangeOrderStage.payjoinSetup:
      return _caption(sending, details: labels.paymentOrderPayjoinSetup);
    case ExchangeOrderStage.payjoinReady:
      return _caption(sending, details: labels.paymentOrderPayjoinReady);
    case ExchangeOrderStage.payjoinPaused:
      return _caption(
        labels.paymentStatusPaymentPaused,
        details: labels.paymentStatusPaymentPausedDetails,
      );
    case ExchangeOrderStage.payjoinExpired:
      return _caption(
        labels.paymentStatusPayjoinExpired,
        details: labels.paymentStatusPayjoinSendExpired,
      );
    case ExchangeOrderStage.sent:
      return (
        headline: paid,
        line: TransactionPaymentText.text(
          labels.paymentOrderWaitingConfirmation,
        ),
        details:
            _amountChanged(order, pay: !credits) ??
            TransactionPaymentText.text(
              _sentDetails(status, labels, credits: credits, rail: rail),
            ),
      );
    case ExchangeOrderStage.payingOut:
      return _caption(
        paid,
        line: labels.paymentStatusPayoutInProgress,
        details: credits
            ? labels.paymentOrderSellCrediting
            : labels.paymentOrderPayingOut(rail),
      );
    case ExchangeOrderStage.payoutDelayed:
      return _caption(
        paid,
        line: labels.paymentOrderPayoutDelayed,
        details: credits
            ? labels.paymentOrderCreditDelayedDetails
            : labels.paymentOrderPayoutDelayedDetails,
      );
    case ExchangeOrderStage.done:
      return _caption(
        paid,
        line: credits
            ? labels.paymentStepInYourBalance
            : rail == _bill
            ? labels.paymentOrderBillPaid
            : labels.paymentStatusBuyPayoutSent,
        details: credits
            ? labels.paymentOrderSellCredited
            : labels.paymentOrderPaidOut(rail),
      );
    case ExchangeOrderStage.payoutFailed:
      return _caption(
        labels.paymentOrderPayoutFailed,
        details: wallet == null
            ? null
            : credits
            ? labels.paymentOrderSellPayoutFailedDetails
            : labels.paymentOrderPayoutFailedDetails,
      );
    case ExchangeOrderStage.paymentFailed:
      return _caption(labels.paymentStatusPaymentFailed);
    case ExchangeOrderStage.expired:
      return _caption(
        labels.paymentOrderDeadlineExpired,
        details: wallet == null
            ? null
            : labels.paymentOrderDeadlineExpiredDetails,
      );
    case ExchangeOrderStage.cancelled:
      return _caption(
        labels.paymentOrderCancelled,
        details: wallet == null ? null : labels.paymentOrderCancelledDetails,
      );
    case ExchangeOrderStage.sending ||
        ExchangeOrderStage.unconfirmed ||
        ExchangeOrderStage.buying ||
        ExchangeOrderStage.preparing ||
        ExchangeOrderStage.inBatch ||
        ExchangeOrderStage.sendingLightning ||
        ExchangeOrderStage.awaitingClaim ||
        ExchangeOrderStage.payjoinFailed:
      return _caption(
        sending,
        details: switch (wallet) {
          BullExchangeWallet.lightning => labels.paymentOrderPayingInvoice,
          null => null,
          _ => labels.paymentOrderSendingDetails,
        },
      );
  }
}

String _sentDetails(
  ExchangeOrderStatus status,
  TransactionsLocalizations labels, {
  required bool credits,
  required String rail,
}) {
  if (status.payjoin == ExchangeOrderPayjoin.failed) {
    return labels.paymentOrderPayjoinFailedWaiting;
  }
  final network = _network(status, labels);
  if (credits) return labels.paymentOrderSellSentDetails(network);
  return rail == _bill
      ? labels.paymentOrderBillSentDetails(network)
      : labels.paymentOrderPaySentDetails(network);
}

/// The exchange repriced the order on what came in. [pay] says the recipient
/// gets less, so more than asked for is not mentioned.
TransactionPaymentText? _amountChanged(Order order, {required bool pay}) {
  final change = switch (order) {
    SellOrder(:final payinAmountChanged) ||
    FiatPaymentOrder(:final payinAmountChanged) => payinAmountChanged,
    _ => null,
  };
  if (change == null) return null;
  final received = ConvertAmount.btcToSats(change.receivedAmount);
  final requested = ConvertAmount.btcToSats(change.requestedAmount);
  if (received == requested || (pay && received > requested)) return null;
  return TransactionPaymentText.amountChanged(
    receivedSat: received,
    requestedSat: requested,
    pay: pay,
  );
}

String _network(ExchangeOrderStatus status, TransactionsLocalizations labels) =>
    status.scene.wallet == BullExchangeWallet.liquid
    ? labels.transactionNetworkLiquid
    : labels.transactionNetworkBitcoin;

const _bill = 'bill';

/// How a recipient is paid, as the payout sentences name it.
String _rail(OrderPaymentMethod method) => switch (method) {
  OrderPaymentMethod.billPayment => _bill,
  OrderPaymentMethod.bankTransfer ||
  OrderPaymentMethod.eTransferArs => 'bankTransfer',
  // The exchange names every Colombian payout the same, Nequi included.
  OrderPaymentMethod.bankTransferCop => 'cop',
  OrderPaymentMethod.eTransfer => 'eTransfer',
  OrderPaymentMethod.sepa => 'sepa',
  OrderPaymentMethod.spei => 'spei',
  OrderPaymentMethod.ibanCrc || OrderPaymentMethod.ibanUsd => 'sinpe',
  _ => 'other',
};

int? _sats(double amount, String currency) => switch (currency) {
  'BTC' ||
  'LBTC' ||
  'L-BTC' when amount.isFinite && amount > 0 => ConvertAmount.btcToSats(amount),
  _ => null,
};

({num value, String currency})? _fiat(double amount, String currency) =>
    currency.isNotEmpty && amount.isFinite && amount > 0
    ? (value: amount, currency: currency)
    : null;
