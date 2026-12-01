import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';

/// The network an exchange payin order involves: its crypto payin rail first,
/// then its crypto payout rail. Null when both legs are fiat, which this app
/// cannot draw as a chain payment.
BullPaymentNetwork? payinOrderPaymentNetwork(Order order) =>
    _network(order.payinMethod) ?? _network(order.payoutMethod);

BullPaymentNetwork? _network(OrderPaymentMethod method) => switch (method) {
  OrderPaymentMethod.bitcoin => BullPaymentNetwork.bitcoin,
  OrderPaymentMethod.liquid => BullPaymentNetwork.liquid,
  OrderPaymentMethod.lnAddress ||
  OrderPaymentMethod.lnInvoice ||
  OrderPaymentMethod.lnUrl => BullPaymentNetwork.lightning,
  _ => null,
};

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

/// Index of the status the order is in, from the order alone: placed, payment
/// detected, then payout in progress.
int _reached(Order order) => switch (order.payinStatus) {
  OrderPayinStatus.inProgress ||
  OrderPayinStatus.underReview ||
  OrderPayinStatus.awaitingConfirmation => 1,
  OrderPayinStatus.notStarted ||
  OrderPayinStatus.awaitingPayment ||
  OrderPayinStatus.rejected ||
  OrderPayinStatus.unknown => 0,
  OrderPayinStatus.completed => 2,
};

/// Statuses of an exchange payin order (a sell or a pay), in order: order
/// placed, payment detected, payout in progress, then paid out. [steps] holds
/// the labels of the order's own payout kind; the last one reads "Paid" when
/// the exchange pays over Lightning.
///
/// A fiat payin (a SINPE transfer) is still detected, not broadcast: the four
/// statuses fit either rail.
BullPaymentProgress payinOrderPaymentProgress({
  required List<String> steps,
  required Order order,
}) {
  assert(steps.length == 4);
  if (payinOrderDelivered(order)) {
    return BullPaymentProgress(steps: steps, completed: steps.length);
  }
  final reached = _reached(order);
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

BullPaymentPhase payinOrderPaymentPhase(Order order) {
  if (payinOrderDelivered(order)) return BullPaymentPhase.success;
  if (payinOrderFailed(order)) return BullPaymentPhase.failed;
  return BullPaymentPhase.sending;
}
