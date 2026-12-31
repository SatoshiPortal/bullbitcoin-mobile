import 'package:exchange/exchange.dart';

/// Whether [order] can still be confirmed or paid.
bool isReopenable(Order order) =>
    !order.orderStatus.isTerminal &&
    order.payinAmount > 0 &&
    order.payoutAmount > 0 &&
    switch (order) {
      BuyOrder() => order.orderStatus == OrderStatus.awaitingConfirmation,
      SellOrder() || FiatPaymentOrder() => switch (order.payinStatus) {
        OrderPayinStatus.notStarted || OrderPayinStatus.awaitingPayment => true,
        _ => false,
      },
      _ => false,
    };

/// The network [order] is paid on, null when it is not paid in bitcoin.
BtcNetwork? payinNetworkOf(Order order) => switch (order.payinMethod) {
  OrderPaymentMethod.bitcoin => BtcNetwork.bitcoin,
  OrderPaymentMethod.liquid => BtcNetwork.liquid,
  OrderPaymentMethod.lnAddress ||
  OrderPaymentMethod.lnInvoice ||
  OrderPaymentMethod.lnUrl => BtcNetwork.lightning,
  _ => null,
};
