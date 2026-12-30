import 'package:bull_logger/bull_logger.dart';
import 'package:exchange/exchange.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/src/domain/transaction_failure.dart';

/// Gives an expired buy, sell or pay order a new price and a new deadline.
class RefreshTransactionOrderUsecase {
  final Exchange _exchange;

  const RefreshTransactionOrderUsecase(this._exchange);

  @useResult
  Future<Result<Order, TransactionFailure>> execute(Order order) async {
    final session = _exchange.currentSession;
    if (session == null) {
      return const Err(TransactionOrderActionFailure('Signed out'));
    }
    final orders = _exchange.orders(session.environment);
    final id = order.orderId;
    final Result<Order, ExchangeFailure>? refreshed = switch (order) {
      BuyOrder() => await orders.refreshBuyOrder(id),
      SellOrder() => await orders.refreshSellOrder(id),
      FiatPaymentOrder() => await orders.refreshPayOrder(id),
      _ => null,
    };
    switch (refreshed) {
      case Ok(:final value) when _hasNewPrice(value):
        return Ok(value);
      // The exchange answers an order it cannot price again as it stands.
      case Err(failure: final ExchangeOrderRejectedFailure failure):
        log.warning('Exchange order refresh refused', error: '$failure');
        return const Err(TransactionOrderNotRefreshableFailure());
      case null || Ok():
        log.warning('Exchange order refresh gave no new price');
        return const Err(TransactionOrderNotRefreshableFailure());
      case Err(:final failure):
        log.warning('Exchange order refresh failed', error: '$failure');
        return Err(
          TransactionOrderActionFailure(
            'Refresh failed: ${failure.runtimeType}',
          ),
        );
    }
  }

  bool _hasNewPrice(Order order) =>
      !order.orderStatus.isTerminal &&
      order.payinAmount > 0 &&
      order.payoutAmount > 0;
}
