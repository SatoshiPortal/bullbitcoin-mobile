import 'package:bull_ui/bull_ui.dart';
import 'package:swaps/order_swaps.dart';

import '../domain/transaction_settlement.dart';
import 'send_payment_policy.dart';

/// What the Exchange scene draws for an order swap: the wallet that pays in,
/// Bull, then the network the payout leaves on. One leg per status.
BullExchangeScene orderSwapExchangeScene(OrderSwapRecord record) {
  final observable = orderSwapPayoutObservable(record);
  return BullExchangeScene(
    kind: BullExchangeKind.orderSwap,
    wallet: switch (record.outNetwork) {
      OrderSwapNetwork.bitcoin => BullExchangeWallet.bitcoin,
      OrderSwapNetwork.liquid => BullExchangeWallet.liquid,
      OrderSwapNetwork.lightning => BullExchangeWallet.lightning,
    },
    legs: [
      BullExchangeLeg.payin,
      BullExchangeLeg.payin,
      BullExchangeLeg.seal,
      BullExchangeLeg.payout,
      if (observable) BullExchangeLeg.payout,
    ],
    broadcastSteps: observable ? const {1, 3} : const {1},
  );
}

/// [progress] with the Exchange scene of [record] attached.
BullPaymentProgress _drawn(
  BullPaymentProgress progress,
  OrderSwapRecord record,
) => BullPaymentProgress(
  steps: progress.steps,
  completed: progress.completed,
  currentState: progress.currentState,
  failedAt: progress.failedAt,
  skippedAt: progress.skippedAt,
  refund: progress.refund,
  currentFraction: progress.currentFraction,
  sentStep: progress.sentStep,
  exchange: orderSwapExchangeScene(record),
);

/// Statuses of an exchange order swap seen from its record alone, as the
/// details screen holds it: [steps] has the four labels of [orderPaymentProgress]
/// or, when the payout lands in a wallet of this app
/// ([orderSwapPayoutObservable]), five: payin sending, payin broadcast,
/// payout in progress, payout broadcast, confirmed.
///
/// With an observable payout the last status is the wallet observing the payout
/// transaction as [confirmed], never the exchange's `completed`.
BullPaymentProgress orderSwapDetailsProgress({
  required List<String> steps,
  required OrderSwapRecord record,
  bool confirmed = false,
}) => _drawn(
  _orderSwapProgress(steps: steps, record: record, confirmed: confirmed),
  record,
);

BullPaymentProgress _orderSwapProgress({
  required List<String> steps,
  required OrderSwapRecord record,
  required bool confirmed,
}) {
  final observable = orderSwapPayoutObservable(record);
  assert(steps.length == (observable ? 5 : 4));
  final status = record.localStatus;
  final underReview = record.order?.requiresManualReview ?? false;
  final base = orderPaymentProgress(
    steps: steps.sublist(0, 4),
    status: status,
    payinTxid: record.localPayinTransactionId,
    underReview: underReview,
  );
  if (!observable) return base;
  final payoutKnown = orderSwapPayoutTxId(record) != null;
  final paysOut =
      status == OrderSwapLocalStatus.payoutInProgress ||
      status == OrderSwapLocalStatus.completed;
  if (!paysOut) {
    return BullPaymentProgress(
      steps: steps,
      completed: base.completed,
      currentState: base.currentState,
      failedAt: base.failedAt,
      refund: base.refund,
    );
  }
  if (!payoutKnown) {
    return BullPaymentProgress(
      steps: steps,
      completed: 2,
      currentState: status == OrderSwapLocalStatus.completed
          ? BullPaymentStepState.held
          : BullPaymentStepState.active,
    );
  }
  // Only the exchange's completion lets the confirmation end the payment,
  // the same condition as [orderSwapDetailsPhase].
  return confirmed && status == OrderSwapLocalStatus.completed
      ? BullPaymentProgress(steps: steps, completed: steps.length)
      : BullPaymentProgress(
          steps: steps,
          completed: 3,
          currentState: BullPaymentStepState.broadcast,
        );
}

/// Success needs the confirmed payout when it is observable, else the
/// exchange's completion.
BullPaymentPhase orderSwapDetailsPhase({
  required OrderSwapRecord record,
  bool confirmed = false,
}) {
  final phase = orderPaymentPhase(
    record.localStatus,
    hasFundsMoved: record.hasFundsMoved,
  );
  if (phase == BullPaymentPhase.success && orderSwapPayoutObservable(record)) {
    return confirmed && orderSwapPayoutTxId(record) != null
        ? BullPaymentPhase.success
        : BullPaymentPhase.sending;
  }
  return phase ?? BullPaymentPhase.sending;
}
