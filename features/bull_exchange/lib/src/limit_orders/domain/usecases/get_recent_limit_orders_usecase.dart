import 'package:bull_exchange/src/exchange_answers.dart';
import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart';

/// Reads the recent limit orders of the exchange's current session.
class GetRecentLimitOrdersUsecase {
  final Exchange _exchange;

  const GetRecentLimitOrdersUsecase(this._exchange);

  Future<Result<List<LimitOrder>, ExchangeReadFailure>> execute(
    ExchangeSession session,
  ) async => readOfResult(await _exchange.limitOrders.listRecent(session));
}
