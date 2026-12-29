import 'package:exchange/exchange.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/src/domain/transaction_failure.dart';

/// Whether [order] can be cancelled: a buy, sell or pay nothing was paid for.
bool canCancelOrder(Order order) =>
    (order is BuyOrder || order is SellOrder || order is FiatPaymentOrder) &&
    switch (order.payinStatus) {
      OrderPayinStatus.notStarted || OrderPayinStatus.awaitingPayment => true,
      _ => false,
    } &&
    switch (order.orderStatus) {
      OrderStatus.inProgress ||
      OrderStatus.awaitingConfirmation ||
      OrderStatus.expired ||
      OrderStatus.orderExpired => true,
      _ => false,
    };

/// Cancels an order nothing was paid for.
class CancelTransactionOrderUsecase {
  final Exchange _exchange;

  const CancelTransactionOrderUsecase(this._exchange);

  @useResult
  Future<Result<Order, TransactionFailure>> execute(String orderId) async {
    final session = _exchange.currentSession;
    if (session == null) {
      return const Err(TransactionOrderActionFailure('Signed out'));
    }
    final orders = _exchange.orders(session.environment);
    final write = await _exchange.writeGate.run(
      session,
      FinancialWriteKind.orderCancel,
      () => orders.cancelOrder(orderId),
    );
    return switch (write) {
      GateAdmitted(result: WriteDone(:final value)) => _cancelled(value),
      // It may have gone through: the order itself tells.
      GateAdmitted(result: WriteOutcomeUnknown()) => switch (await orders
          .getOrder(orderId)) {
        Ok(:final value) => _cancelled(value),
        Err() => const Err(TransactionOrderActionFailure('Cancel unknown')),
      },
      GateRefused() ||
      GateAdmitted(
        result: WriteRefused() || WriteNotSent() || WriteSessionRejected(),
      ) => const Err(TransactionOrderActionFailure('Cancel not done')),
    };
  }

  /// The exchange answers an order it cannot cancel as it stands.
  Result<Order, TransactionFailure> _cancelled(Order order) =>
      order.orderStatus == OrderStatus.canceled
      ? Ok(order)
      : const Err(TransactionOrderActionFailure('Order not cancelled'));
}
