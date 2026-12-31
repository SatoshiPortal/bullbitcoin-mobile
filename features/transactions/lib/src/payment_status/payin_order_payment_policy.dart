import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';

import 'exchange_order_status.dart';

/// The exchange says a payout that is still going out is late.
const _payoutDelayedCode = 'PAYOUT_PROCESSING_DELAYED';

/// Where a sell or a pay stands, or null for any other order. The user's bitcoin
/// on the network is their own part: the exchange locks the rate on it, and what
/// follows is the payout.
///
/// [paying] is set while this app sends the bitcoin and [payinSent] once it has,
/// before the exchange reports it. [payjoin] is what this wallet knows of the
/// Payjoin it pays with.
ExchangeOrderStatus? payinOrderStatus(
  Order order, {
  bool paying = false,
  bool payinSent = false,
  ExchangeOrderPayjoin payjoin = ExchangeOrderPayjoin.none,
}) {
  final kind = switch (order) {
    SellOrder() => BullExchangeKind.sell,
    FiatPaymentOrder() => BullExchangeKind.pay,
    _ => null,
  };
  if (kind == null) return null;
  final wallet = exchangeWalletOf(order.payinMethod);
  final onChain =
      wallet == BullExchangeWallet.bitcoin ||
      wallet == BullExchangeWallet.liquid;
  final sell = kind == BullExchangeKind.sell;
  final own = [
    if (payjoin != ExchangeOrderPayjoin.none) ...[
      ExchangeOrderStep.payjoinSetup,
      switch (payjoin) {
        ExchangeOrderPayjoin.failed => ExchangeOrderStep.payjoinFailed,
        ExchangeOrderPayjoin.paused => ExchangeOrderStep.payjoinPaused,
        _ => ExchangeOrderStep.payjoinReady,
      },
      ExchangeOrderStep.sent,
    ] else if (onChain) ...[
      ExchangeOrderStep.sending,
      ExchangeOrderStep.sent,
    ] else if (sell) ...[
      ExchangeOrderStep.paying,
      ExchangeOrderStep.received,
    ] else
      ExchangeOrderStep.sent,
  ];
  final steps = [
    ...own,
    if (!sell)
      ExchangeOrderStep.payingOut
    else if (onChain)
      ExchangeOrderStep.confirmed,
    sell && order.isBalancePayout
        ? ExchangeOrderStep.credited
        : ExchangeOrderStep.paidOut,
  ];
  final stage = _stage(
    order,
    payjoin,
    onChain: onChain,
    paying: paying,
    payinSent: payinSent,
  );
  return ExchangeOrderStatus(
    stage: stage,
    payjoin: payjoin,
    steps: steps,
    scene: BullExchangeScene(
      kind: kind,
      wallet: wallet,
      // A sell pays out to a fiat balance or to a bank; a pay with no bitcoin is
      // drawn from a fiat balance unless its payin is a bank transfer.
      fiatBalance: sell
          ? order.isBalancePayout
          : wallet != null || order.payinMethod.isBalance,
      expired: stage == ExchangeOrderStage.expired,
      legs: [
        for (final _ in own) BullExchangeLeg.payin,
        for (var i = own.length; i < steps.length - 1; i++)
          sell ? BullExchangeLeg.seal : BullExchangeLeg.payout,
        BullExchangeLeg.payout,
      ],
    ),
    completed: switch (stage) {
      ExchangeOrderStage.done => steps.length,
      ExchangeOrderStage.sent => own.length,
      // The money of a confirmed sell only has its last status left.
      ExchangeOrderStage.payingOut ||
      ExchangeOrderStage.payoutDelayed => sell ? steps.length - 1 : own.length,
      ExchangeOrderStage.payoutFailed => steps.length - 1,
      ExchangeOrderStage.payjoinReady ||
      ExchangeOrderStage.payjoinPaused ||
      ExchangeOrderStage.payjoinExpired => 1,
      // The bitcoin was sent, but never made it into the order.
      ExchangeOrderStage.paymentFailed => own.length - 1,
      ExchangeOrderStage.cancelled when payinSent || _seen(order.payinStatus) =>
        own.length - 1,
      _ => 0,
    },
  );
}

ExchangeOrderStage _stage(
  Order order,
  ExchangeOrderPayjoin payjoin, {
  required bool onChain,
  required bool paying,
  required bool payinSent,
}) {
  if (order.isPayoutCompleted) return ExchangeOrderStage.done;
  if (order.isCancelled()) return ExchangeOrderStage.cancelled;
  final paid = order.isPayinCompleted;
  if (exchangeOrderBroke(order)) {
    return paid
        ? ExchangeOrderStage.payoutFailed
        : ExchangeOrderStage.paymentFailed;
  }
  if (paid) {
    return order.message.code == _payoutDelayedCode
        ? ExchangeOrderStage.payoutDelayed
        : ExchangeOrderStage.payingOut;
  }
  // Bitcoin on the network can still be credited, whatever the deadline says.
  if (onChain && (payinSent || _seen(order.payinStatus))) {
    return ExchangeOrderStage.sent;
  }
  switch (payjoin) {
    case ExchangeOrderPayjoin.setup:
      return ExchangeOrderStage.payjoinSetup;
    case ExchangeOrderPayjoin.ready:
      return ExchangeOrderStage.payjoinReady;
    case ExchangeOrderPayjoin.paused:
      return ExchangeOrderStage.payjoinPaused;
    case ExchangeOrderPayjoin.expired:
      return ExchangeOrderStage.payjoinExpired;
    case ExchangeOrderPayjoin.none || ExchangeOrderPayjoin.failed:
      break;
  }
  if (paying || payinSent) return ExchangeOrderStage.sending;
  if (order.isExpired()) return ExchangeOrderStage.expired;
  return _seen(order.payinStatus)
      ? ExchangeOrderStage.sending
      : ExchangeOrderStage.awaitingPayment;
}

/// The exchange has seen the payin.
bool _seen(OrderPayinStatus status) => switch (status) {
  OrderPayinStatus.inProgress ||
  OrderPayinStatus.underReview ||
  OrderPayinStatus.awaitingConfirmation ||
  OrderPayinStatus.completed => true,
  OrderPayinStatus.notStarted ||
  OrderPayinStatus.awaitingPayment ||
  OrderPayinStatus.rejected ||
  OrderPayinStatus.unknown => false,
};
