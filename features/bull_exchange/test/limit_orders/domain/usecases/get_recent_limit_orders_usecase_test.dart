import 'package:bull_exchange/src/limit_orders/domain/usecases/get_recent_limit_orders_usecase.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import '../../limit_order_fixtures.dart';
import '../../limit_test_orders.dart';

void main() {
  test(
    'reads the recent orders for the session',
    () async {
      final orders = LimitTestOrders()..recent = Ok([limitOrder(id: 'lo-7')]);
      final read = await GetRecentLimitOrdersUsecase(
        exchangeForTesting(
          access: fixedAccessForTesting(
            const ExchangeAccessSignedIn(limitSession),
          ),
          limitOrders: orders,
        ),
      ).execute(limitSession);
      expect(
        (read as Ok<List<LimitOrder>, ExchangeReadFailure>).value.single.id,
        'lo-7',
      );
      expect(orders.log, ['recent']);
      expect(orders.sessions, [limitSession]);
    },
  );

  test('a failed read is never a list', () async {
    final read = await GetRecentLimitOrdersUsecase(
      exchangeForTesting(
        limitOrders: LimitTestOrders()
          ..recent = const Err(
            ExchangeSessionRejectedFailure(ExchangeSessionRejection.server),
          ),
      ),
    ).execute(limitSession);
    expect(
      read,
      isA<Err<List<LimitOrder>, ExchangeReadFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<ExchangeSessionRejectedFailure>(),
      ),
    );
  });
}
