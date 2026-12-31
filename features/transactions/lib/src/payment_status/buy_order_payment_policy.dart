import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';

import 'exchange_order_status.dart';

/// Where a buy stands. Confirming one takes the money from the balance at once:
/// that is the purchase, and what follows is its payout.
///
/// [confirming] is set while this app confirms the order, before the exchange
/// reports it, and [received] once this wallet sees the payout. [payjoin] is
/// what it knows of the order's Payjoin.
ExchangeOrderStatus buyOrderStatus(
  BuyOrder order, {
  bool confirming = false,
  bool received = false,
  ExchangeOrderPayjoin payjoin = ExchangeOrderPayjoin.none,
}) {
  final outcome = _payjoin(order, payjoin);
  final stage = _stage(
    order,
    outcome,
    confirming: confirming,
    received: received,
  );
  final wallet = exchangeWalletOf(order.payoutMethod);
  final steps = [
    ExchangeOrderStep.bought,
    ...switch (wallet) {
      BullExchangeWallet.lightning => [
        order.payoutMethod == OrderPaymentMethod.lnUrl
            ? ExchangeOrderStep.awaitingClaim
            : ExchangeOrderStep.sendingPayout,
        ExchangeOrderStep.bitcoinReceived,
      ],
      BullExchangeWallet.liquid => const [
        ExchangeOrderStep.preparing,
        ExchangeOrderStep.bitcoinSent,
      ],
      _ when outcome != ExchangeOrderPayjoin.none => [
        ExchangeOrderStep.payjoinSetup,
        outcome == ExchangeOrderPayjoin.failed
            ? ExchangeOrderStep.payjoinFailed
            : ExchangeOrderStep.payjoinReady,
        ExchangeOrderStep.bitcoinSent,
      ],
      _ => [
        ExchangeOrderStep.preparing,
        // Once sent, only a batched payout still has its schedule.
        if (stage != ExchangeOrderStage.done ||
            order.scheduledPayoutTime != null)
          ExchangeOrderStep.inBatch,
        ExchangeOrderStep.bitcoinSent,
      ],
    },
  ];
  return ExchangeOrderStatus(
    stage: stage,
    payjoin: outcome,
    steps: steps,
    scene: BullExchangeScene(
      kind: BullExchangeKind.buy,
      wallet: wallet ?? BullExchangeWallet.bitcoin,
      fiatBalance: order.payinMethod.isBalance,
      expired: stage == ExchangeOrderStage.expired,
      legs: [
        BullExchangeLeg.payin,
        for (var i = 1; i < steps.length - 1; i++)
          wallet == BullExchangeWallet.lightning
              ? BullExchangeLeg.payout
              : BullExchangeLeg.seal,
        BullExchangeLeg.payout,
      ],
    ),
    completed: switch (stage) {
      ExchangeOrderStage.done => steps.length,
      ExchangeOrderStage.inBatch || ExchangeOrderStage.payjoinReady => 2,
      ExchangeOrderStage.payjoinFailed ||
      ExchangeOrderStage.payoutFailed => steps.length - 1,
      ExchangeOrderStage.preparing ||
      ExchangeOrderStage.payjoinSetup ||
      ExchangeOrderStage.sendingLightning ||
      ExchangeOrderStage.awaitingClaim => 1,
      _ => 0,
    },
  );
}

/// The exchange has the last word on a Payjoin once it paid the order out.
ExchangeOrderPayjoin _payjoin(BuyOrder order, ExchangeOrderPayjoin known) =>
    switch (order.payjoinOutcome) {
      OrderPayjoinOutcome.none => ExchangeOrderPayjoin.none,
      OrderPayjoinOutcome.succeeded => ExchangeOrderPayjoin.ready,
      OrderPayjoinOutcome.plainSend => ExchangeOrderPayjoin.failed,
      OrderPayjoinOutcome.inProgress ||
      OrderPayjoinOutcome.abandoned => switch (known) {
        ExchangeOrderPayjoin.ready => ExchangeOrderPayjoin.ready,
        ExchangeOrderPayjoin.failed ||
        ExchangeOrderPayjoin.expired => ExchangeOrderPayjoin.failed,
        _ => ExchangeOrderPayjoin.setup,
      },
    };

ExchangeOrderStage _stage(
  BuyOrder order,
  ExchangeOrderPayjoin payjoin, {
  required bool confirming,
  required bool received,
}) {
  // On the network counts as sent: its confirmation is certain. A transaction
  // already sent can still arrive whatever became of the order.
  if (order.isPayoutCompleted || order.transactionId != null || received) {
    return ExchangeOrderStage.done;
  }
  if (order.isCancelled()) return ExchangeOrderStage.cancelled;
  final paid = order.isPayinCompleted;
  if (exchangeOrderBroke(order)) {
    return paid
        ? ExchangeOrderStage.payoutFailed
        : ExchangeOrderStage.paymentFailed;
  }
  if (!paid) {
    if (confirming) return ExchangeOrderStage.buying;
    if (order.isExpired()) return ExchangeOrderStage.expired;
    return order.isPending()
        ? ExchangeOrderStage.unconfirmed
        : ExchangeOrderStage.buying;
  }
  if (order.payoutStatus == OrderPayoutStatus.awaitingClaim) {
    return ExchangeOrderStage.awaitingClaim;
  }
  if (exchangeWalletOf(order.payoutMethod) == BullExchangeWallet.lightning) {
    return ExchangeOrderStage.sendingLightning;
  }
  return switch (payjoin) {
    ExchangeOrderPayjoin.none =>
      order.payoutStatus == OrderPayoutStatus.scheduled
          ? ExchangeOrderStage.inBatch
          : ExchangeOrderStage.preparing,
    ExchangeOrderPayjoin.ready => ExchangeOrderStage.payjoinReady,
    ExchangeOrderPayjoin.failed => ExchangeOrderStage.payjoinFailed,
    _ => ExchangeOrderStage.payjoinSetup,
  };
}
