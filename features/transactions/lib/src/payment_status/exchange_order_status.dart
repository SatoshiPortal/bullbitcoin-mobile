import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';

/// Where a buy, sell or pay order stands, from its own record and what this
/// app knows of the payment. Everything the status page says about the order
/// follows from it.
enum ExchangeOrderStage {
  /// A buy the user has not confirmed: nothing was charged.
  unconfirmed,

  /// A buy being paid from the user's balance.
  buying,

  /// Paid for: the payout of a buy is being readied, or waits for its batch.
  preparing,
  inBatch,

  /// The payout of a buy leaves over Lightning, or waits for the user to claim
  /// it.
  sendingLightning,
  awaitingClaim,

  /// A sell or a pay whose bitcoin has not come in, and this app is not sending
  /// it.
  awaitingPayment,

  /// This app is sending the bitcoin of a sell or a pay.
  sending,

  /// The two sides arrange a Payjoin, then send it. It pauses when this wallet
  /// cannot finish it yet, and may still go through once expired.
  payjoinSetup,
  payjoinReady,
  payjoinPaused,
  payjoinExpired,

  /// The Payjoin of a buy failed; its regular payout is still to come.
  payjoinFailed,

  /// The bitcoin of a sell or a pay is on the network.
  sent,

  /// Bull pays a sell or a pay out; late when the exchange says so.
  payingOut,
  payoutDelayed,

  /// The payout is out.
  done,

  /// The payout failed: the order keeps what the user paid.
  payoutFailed,

  /// The order ended before it was paid for.
  paymentFailed,
  expired,
  cancelled;

  BullPaymentPhase get phase => switch (this) {
    done => BullPaymentPhase.success,
    payoutFailed ||
    paymentFailed ||
    expired ||
    cancelled => BullPaymentPhase.failed,
    _ => BullPaymentPhase.sending,
  };
}

/// What became of the Payjoin of an order. [setup] and [ready] are still on
/// their way, [ready] also once it was sent.
enum ExchangeOrderPayjoin { none, setup, ready, paused, expired, failed }

/// One status of the list beside the drawing.
enum ExchangeOrderStep {
  // The user's own part.
  bought,
  paying,
  sending,
  sent,
  received,
  payjoinSetup,
  payjoinReady,
  payjoinPaused,
  payjoinFailed,

  // The payout.
  preparing,
  inBatch,
  sendingPayout,
  awaitingClaim,
  bitcoinSent,
  bitcoinReceived,
  confirmed,
  payingOut,
  credited,
  paidOut,
}

/// The statuses of an order at one [stage], in order, and how to draw them.
final class ExchangeOrderStatus {
  final ExchangeOrderStage stage;
  final ExchangeOrderPayjoin payjoin;
  final List<ExchangeOrderStep> steps;
  final BullExchangeScene scene;

  /// Statuses behind the order. Of a failed one, the status it broke at.
  final int completed;

  const ExchangeOrderStatus({
    required this.stage,
    required this.payjoin,
    required this.steps,
    required this.scene,
    required this.completed,
  });

  BullPaymentPhase get phase => stage.phase;

  /// [labels] names each of [steps].
  BullPaymentProgress progress(List<String> labels) {
    final skipped = steps.indexOf(ExchangeOrderStep.payjoinFailed);
    return BullPaymentProgress(
      steps: labels,
      completed: completed,
      failedAt: phase == BullPaymentPhase.failed ? completed : null,
      skippedAt: skipped < 0 ? null : skipped,
      exchange: scene,
      currentState: switch (stage) {
        ExchangeOrderStage.unconfirmed ||
        ExchangeOrderStage.awaitingPayment ||
        ExchangeOrderStage.awaitingClaim ||
        ExchangeOrderStage.payoutDelayed ||
        ExchangeOrderStage.payjoinPaused ||
        ExchangeOrderStage.payjoinExpired => BullPaymentStepState.held,
        // The bitcoin is in; the network has not confirmed it yet.
        ExchangeOrderStage.sent => BullPaymentStepState.waiting,
        _ => BullPaymentStepState.active,
      },
    );
  }
}

/// The wallet network of a crypto payment method, null for any other.
BullExchangeWallet? exchangeWalletOf(OrderPaymentMethod method) =>
    switch (method) {
      OrderPaymentMethod.bitcoin => BullExchangeWallet.bitcoin,
      OrderPaymentMethod.liquid => BullExchangeWallet.liquid,
      OrderPaymentMethod.lnAddress ||
      OrderPaymentMethod.lnInvoice ||
      OrderPaymentMethod.lnUrl => BullExchangeWallet.lightning,
      _ => null,
    };

/// The exchange could not take the payin, or pay the order out.
bool exchangeOrderBroke(Order order) =>
    order.payoutStatus == OrderPayoutStatus.failed ||
    order.payoutStatus == OrderPayoutStatus.canceled ||
    order.payinStatus == OrderPayinStatus.rejected ||
    order.orderStatus.isFailed ||
    order.orderStatus.isRejected;
