import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';

import 'exchange_order_status.dart';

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
/// labels).
BullPaymentProgress genericOrderPaymentProgress({
  required List<String> steps,
  required Order order,
}) {
  assert(steps.length == 4);
  if (_delivered(order)) {
    return BullPaymentProgress(steps: steps, completed: steps.length);
  }
  final reached = _genericReached(order);
  if (_failed(order)) {
    final failedAt = (reached + 1).clamp(0, steps.length - 1);
    return BullPaymentProgress(
      steps: steps,
      completed: failedAt,
      failedAt: failedAt,
    );
  }
  return BullPaymentProgress(steps: steps, completed: reached);
}

BullPaymentPhase genericOrderPaymentPhase(Order order) {
  if (_delivered(order)) return BullPaymentPhase.success;
  if (_failed(order)) return BullPaymentPhase.failed;
  return BullPaymentPhase.sending;
}

/// The exchange paid the order out. This app cannot observe the payout in the
/// destination account, so there is no confirmed status beyond it.
bool _delivered(Order order) =>
    order.payoutStatus == OrderPayoutStatus.completed;

/// The order ended without being paid out.
bool _failed(Order order) =>
    !_delivered(order) &&
    (exchangeOrderBroke(order) || order.isCancelled() || order.isExpired());
