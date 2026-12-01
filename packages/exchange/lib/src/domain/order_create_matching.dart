import 'package:meta/meta.dart';

import 'entities/limit_order.dart';
import 'entities/limit_order_draft.dart';
import 'entities/order.dart';

/// What an order create sent, to find the created order among the recent ones
/// when the create's outcome is unknown. No address and no secret: the type,
/// the amount and what it is counted in.
@immutable
final class OrderCreateSent {
  final OrderType type;
  final OrderAmount amount;

  /// The fiat currency of the order when the create named one (buy, sell).
  final FiatCurrency? currency;
  final String? recipientId;

  const OrderCreateSent({
    required this.type,
    required this.amount,
    this.currency,
    this.recipientId,
  });
}

/// How long before it was sent a created order may be dated: the create may
/// have waited out its timeouts before the re-read.
const orderCreateWindow = Duration(minutes: 10);

/// The order a create of [sent] at [sentAt] made, among [orders]: the same
/// rule a flow uses to re-read its own create after an unknown outcome. Null
/// can't tell absence from a read that doesn't hold it; the caller keeps the
/// create unverified, never sends it again.
Order? findCreatedOrder(
  OrderCreateSent sent,
  DateTime sentAt,
  List<Order> orders,
) {
  final from = sentAt.subtract(orderCreateWindow);
  final until = sentAt.add(const Duration(minutes: 1));
  for (final order in orders) {
    if (order.orderType == sent.type &&
        !order.createdAt.isBefore(from) &&
        !order.createdAt.isAfter(until) &&
        _orderAmountMatches(order, sent)) {
      return order;
    }
  }
  return null;
}

/// A fiat amount matches the side counted in the currency sent (either side
/// when none was sent) to the cent; a bitcoin amount either side to the sat.
bool _orderAmountMatches(Order order, OrderCreateSent sent) {
  switch (sent.amount) {
    case FiatAmount(:final amount):
      final currency = sent.currency?.code;
      return [
        if (currency == null || order.payinCurrency == currency)
          order.payinAmount,
        if (currency == null || order.payoutCurrency == currency)
          order.payoutAmount,
      ].any((value) => (value - amount).abs() < 0.005);
    case BitcoinAmount(:final amount):
      return [
        order.payinAmount,
        order.payoutAmount,
      ].any((value) => (value - amount).abs() < 0.000000005);
  }
}

/// The limit order a create of [draft] made, in any status, if [orders] holds
/// it: the match a flow uses to re-read its own create after an unknown
/// outcome.
LimitOrder? findCreatedLimitOrder(
  LimitOrderDraft draft,
  List<LimitOrder> orders,
) {
  for (final order in orders) {
    if (order.address == draft.address &&
        order.currencyCode == draft.currency.code &&
        (order.limitPrice - draft.limitPrice).abs() < 0.005 &&
        (order.fiatAmount - draft.fiatAmount).abs() < 0.005) {
      return order;
    }
  }
  return null;
}
