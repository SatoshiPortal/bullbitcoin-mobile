import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/testing.dart';

class _MockOrders extends Mock implements ExchangeOrders {}

SellOrder _sell({
  OrderStatus status = OrderStatus.expired,
  double payin = 0.001,
}) => Order.sell(
  orderId: 'order-1',
  orderType: OrderType.sell,
  message: OrderMessage(code: '', message: ''),
  orderNumber: 1,
  payinAmount: payin,
  payinCurrency: 'BTC',
  payoutAmount: 100,
  payoutCurrency: 'CAD',
  payinMethod: OrderPaymentMethod.bitcoin,
  payoutMethod: OrderPaymentMethod.cadBalance,
  orderStatus: status,
  payinStatus: OrderPayinStatus.awaitingPayment,
  payoutStatus: OrderPayoutStatus.notStarted,
  createdAt: DateTime.utc(2026, 12, 28),
  environment: ExchangeEnvironment.mainnet,
) as SellOrder;

Exchange _signedIn(ExchangeOrders orders) => exchangeForTesting(
  orders: (_) => orders,
  access: fixedAccessForTesting(
    const ExchangeAccessSignedIn(
      ExchangeSession(
        environment: ExchangeEnvironment.mainnet,
        epoch: 1,
        sessionId: 'a',
      ),
    ),
  ),
);

void main() {
  late _MockOrders orders;

  setUp(() {
    orders = _MockOrders();
  });

  Future<Result<Order, TransactionFailure>> refresh(
    Result<SellOrder, ExchangeFailure> answer,
  ) {
    when(() => orders.refreshSellOrder('order-1'))
        .thenAnswer((_) async => answer);
    return RefreshTransactionOrderUsecase(_signedIn(orders)).execute(_sell());
  }

  test('a refreshed order comes back with its new price', () async {
    final result = await refresh(Ok(_sell(status: OrderStatus.inProgress)));
    expect(result, isA<Ok<Order, TransactionFailure>>());
  });

  test('an order the exchange cannot price again is not refreshable', () async {
    for (final answer in <Result<SellOrder, ExchangeFailure>>[
      Ok(_sell()),
      Ok(_sell(status: OrderStatus.inProgress, payin: 0)),
      const Err(ExchangeOrderRejectedFailure(rpcCode: 1)),
    ]) {
      expect(
        await refresh(answer),
        isA<Err<Order, TransactionFailure>>().having(
          (e) => e.failure,
          'failure',
          isA<TransactionOrderNotRefreshableFailure>(),
        ),
      );
    }
  });

  test('a lost connection can be tried again', () async {
    expect(
      await refresh(const Err(ExchangeNetworkFailure())),
      isA<Err<Order, TransactionFailure>>().having(
        (e) => e.failure,
        'failure',
        isA<TransactionOrderActionFailure>(),
      ),
    );
  });

  group('cancelling', () {
    Future<Result<Order, TransactionFailure>> cancel(
      ExchangeWrite<Order> answer,
    ) {
      when(() => orders.cancelOrder('order-1')).thenAnswer((_) async => answer);
      return CancelTransactionOrderUsecase(_signedIn(orders))
          .execute('order-1');
    }

    final cancelled = _sell(status: OrderStatus.canceled);

    test('returns the cancelled order', () async {
      final result = await cancel(WriteDone(cancelled));
      expect((result as Ok<Order, TransactionFailure>).value, cancelled);
    });

    test('an order sent back unchanged was not cancelled', () async {
      expect(
        await cancel(WriteDone(_sell())),
        isA<Err<Order, TransactionFailure>>(),
      );
    });

    test('a refusal changes nothing', () async {
      expect(
        await cancel(const WriteRefused(ExchangeRefusal())),
        isA<Err<Order, TransactionFailure>>(),
      );
      verifyNever(() => orders.getOrder(any()));
    });

    test('an answer that never came is settled by the order itself', () async {
      when(() => orders.getOrder('order-1'))
          .thenAnswer((_) async => Ok(cancelled));
      expect(
        await cancel(const WriteOutcomeUnknown('timeout')),
        isA<Ok<Order, TransactionFailure>>(),
      );
      when(() => orders.getOrder('order-1'))
          .thenAnswer((_) async => Ok(_sell()));
      expect(
        await cancel(const WriteOutcomeUnknown('timeout')),
        isA<Err<Order, TransactionFailure>>(),
      );
    });
  });

  test('a signed-out account cancels nothing', () async {
    final result = await CancelTransactionOrderUsecase(
      exchangeForTesting(orders: (_) => orders),
    ).execute('order-1');
    expect(result, isA<Err<Order, TransactionFailure>>());
    verifyNever(() => orders.cancelOrder(any()));
  });
}
