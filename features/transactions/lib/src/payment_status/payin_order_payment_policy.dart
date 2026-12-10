import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';

/// The Exchange scene kind of an order that pays in to Bull: a sell or a pay.
/// Null for every other kind of order, which has no dedicated scene.
BullExchangeKind? payinOrderKind(Order order) => switch (order) {
  SellOrder() => BullExchangeKind.sell,
  FiatPaymentOrder() => BullExchangeKind.pay,
  _ => null,
};

/// The wallet network the user pays in from, from the payin method alone.
/// Null when the payin is fiat, so the order has no chain leg.
BullExchangeWallet? payinOrderWallet(Order order) =>
    switch (order.payinMethod) {
      OrderPaymentMethod.bitcoin => BullExchangeWallet.bitcoin,
      OrderPaymentMethod.liquid => BullExchangeWallet.liquid,
      OrderPaymentMethod.lnAddress ||
      OrderPaymentMethod.lnInvoice ||
      OrderPaymentMethod.lnUrl => BullExchangeWallet.lightning,
      _ => null,
    };

/// An on-chain payin has four statuses: signing, payin broadcast, payin
/// confirmed, then the payout. A Lightning or fiat payin has no broadcast
/// stage: three.
int payinOrderStepCount(Order order) {
  final wallet = payinOrderWallet(order);
  return wallet == null || wallet == BullExchangeWallet.lightning ? 3 : 4;
}

bool _onChain(Order order) => payinOrderStepCount(order) == 4;

/// What the Exchange scene draws for a sell or a pay, or null for an order
/// with no dedicated scene. The user's payin comes first, Bull's processing
/// follows, and the payout leaves Bull last.
BullExchangeScene? payinOrderExchangeScene(Order order) {
  final kind = payinOrderKind(order);
  if (kind == null) return null;
  final onChain = _onChain(order);
  return BullExchangeScene(
    kind: kind,
    wallet: payinOrderWallet(order),
    // A sell pays out to a fiat balance or to a bank; a pay is drawn from a
    // fiat balance unless its payin is a bank transfer.
    fiatBalance: kind == BullExchangeKind.sell
        ? order.isBalancePayout
        : payinOrderWallet(order) != null || order.payinMethod.isBalance,
    legs: [
      BullExchangeLeg.payin,
      if (onChain) BullExchangeLeg.payin,
      BullExchangeLeg.seal,
      BullExchangeLeg.payout,
    ],
    broadcastSteps: onChain ? const {1} : const {},
  );
}

/// The exchange paid the order out. This app cannot observe the payout in the
/// destination account, so there is no confirmed status beyond it.
bool payinOrderDelivered(Order order) =>
    order.payoutStatus == OrderPayoutStatus.completed;

/// The order ended without being paid out.
bool payinOrderFailed(Order order) =>
    !payinOrderDelivered(order) &&
    (order.payinStatus == OrderPayinStatus.rejected ||
        order.payoutStatus == OrderPayoutStatus.failed ||
        order.payoutStatus == OrderPayoutStatus.canceled ||
        order.orderStatus == OrderStatus.canceled ||
        order.orderStatus == OrderStatus.expired ||
        order.orderStatus == OrderStatus.orderExpired ||
        order.orderStatus == OrderStatus.rejected ||
        order.orderStatus == OrderStatus.failed);

/// Index of the status the order is in, from the order alone. On chain:
/// signing, payin broadcast (seen, waiting for its confirmation), payin
/// confirmed. Otherwise: payin, payin received. A rejected payin was seen.
int _reached(Order order) {
  final onChain = _onChain(order);
  return switch (order.payinStatus) {
    OrderPayinStatus.inProgress ||
    OrderPayinStatus.underReview ||
    OrderPayinStatus.awaitingConfirmation ||
    OrderPayinStatus.rejected => onChain ? 1 : 0,
    OrderPayinStatus.notStarted ||
    OrderPayinStatus.awaitingPayment ||
    OrderPayinStatus.unknown => 0,
    OrderPayinStatus.completed => onChain ? 2 : 1,
  };
}

/// Statuses of an exchange payin order (a sell or a pay), in order. On chain
/// (4): signing, payin broadcast, payin confirmed, then credited or paid.
/// Lightning or fiat payin (3): paying the invoice (or order placed), payin
/// received, then credited or paid. [steps] holds the labels of the order's
/// own rail.
///
/// A payin that was rejected, or an order that ended, fails the first status
/// it did not reach; a payout that failed fails the last one.
BullPaymentProgress payinOrderPaymentProgress({
  required List<String> steps,
  required Order order,
  bool payinSent = false,
}) {
  assert(steps.length == payinOrderStepCount(order));
  final exchange = payinOrderExchangeScene(order);
  if (payinOrderDelivered(order)) {
    return BullPaymentProgress(
      steps: steps,
      completed: steps.length,
      exchange: exchange,
    );
  }
  // An on-chain payin this app broadcast is out before the exchange sees it.
  final reached = _onChain(order) && payinSent
      ? math.max(_reached(order), 1)
      : _reached(order);
  if (payinOrderFailed(order)) {
    final failedAt = (reached + 1).clamp(0, steps.length - 1);
    return BullPaymentProgress(
      steps: steps,
      completed: failedAt,
      failedAt: failedAt,
      exchange: exchange,
    );
  }
  return BullPaymentProgress(
    steps: steps,
    completed: reached,
    exchange: exchange,
    // A payin seen on chain waits for its confirmation.
    currentState: _onChain(order) && reached == 1
        ? BullPaymentStepState.broadcast
        : BullPaymentStepState.active,
  );
}

BullPaymentPhase payinOrderPaymentPhase(Order order) {
  if (payinOrderDelivered(order)) return BullPaymentPhase.success;
  if (payinOrderFailed(order)) return BullPaymentPhase.failed;
  return BullPaymentPhase.sending;
}

/// The network a funding, withdraw, reward or other order with no dedicated
/// scene involves: its crypto payin rail first, then its crypto payout rail.
/// Null when both legs are fiat. Such orders keep the generic network scene.
BullPaymentNetwork? genericOrderPaymentNetwork(Order order) =>
    _genericNetwork(order.payinMethod) ?? _genericNetwork(order.payoutMethod);

BullPaymentNetwork? _genericNetwork(OrderPaymentMethod method) =>
    switch (method) {
      OrderPaymentMethod.bitcoin => BullPaymentNetwork.bitcoin,
      OrderPaymentMethod.liquid => BullPaymentNetwork.liquid,
      OrderPaymentMethod.lnAddress ||
      OrderPaymentMethod.lnInvoice ||
      OrderPaymentMethod.lnUrl => BullPaymentNetwork.lightning,
      _ => null,
    };

int _genericReached(Order order) => switch (order.payinStatus) {
  OrderPayinStatus.inProgress ||
  OrderPayinStatus.underReview ||
  OrderPayinStatus.awaitingConfirmation => 1,
  OrderPayinStatus.notStarted ||
  OrderPayinStatus.awaitingPayment ||
  OrderPayinStatus.rejected ||
  OrderPayinStatus.unknown => 0,
  OrderPayinStatus.completed => 2,
};

/// Statuses of an order with no dedicated scene, in order: order placed,
/// payment detected, payout in progress, then paid out ([steps] has four
/// labels). Unchanged from before the exchange scene existed.
BullPaymentProgress genericOrderPaymentProgress({
  required List<String> steps,
  required Order order,
}) {
  assert(steps.length == 4);
  if (payinOrderDelivered(order)) {
    return BullPaymentProgress(steps: steps, completed: steps.length);
  }
  final reached = _genericReached(order);
  if (payinOrderFailed(order)) {
    final failedAt = (reached + 1).clamp(0, steps.length - 1);
    return BullPaymentProgress(
      steps: steps,
      completed: failedAt,
      failedAt: failedAt,
    );
  }
  return BullPaymentProgress(steps: steps, completed: reached);
}
