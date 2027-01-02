import 'package:exchange/exchange.dart';
import 'package:exchange/src/domain/order_create_matching.dart'
    show findCreatedLimitOrder, orderCreateWindow;
import 'package:test/test.dart';

final _sentAt = DateTime.utc(2026, 11, 24, 8);

Order _order({
  OrderType orderType = OrderType.buy,
  double payinAmount = 100,
  String payinCurrency = 'CAD',
  double payoutAmount = 0.001,
  String payoutCurrency = 'BTC',
  DateTime? createdAt,
}) => Order.buy(
  orderId: 'o-1',
  orderType: orderType,
  message: OrderMessage(code: '', message: ''),
  orderNumber: 1,
  payinAmount: payinAmount,
  payinCurrency: payinCurrency,
  payoutAmount: payoutAmount,
  payoutCurrency: payoutCurrency,
  payinMethod: OrderPaymentMethod.cadBalance,
  payoutMethod: OrderPaymentMethod.bitcoin,
  orderStatus: OrderStatus.awaitingConfirmation,
  payinStatus: OrderPayinStatus.completed,
  payoutStatus: OrderPayoutStatus.notStarted,
  createdAt: createdAt ?? _sentAt,
  bitcoinAddress: 'tb1qbuy',
  environment: ExchangeEnvironment.testnet,
);

Order _created({
  Duration before = const Duration(minutes: 1),
  double payinAmount = 100,
  double payoutAmount = 0.001,
  String payinCurrency = 'CAD',
  String payoutCurrency = 'BTC',
}) => _order(
  createdAt: _sentAt.subtract(before),
  payinAmount: payinAmount,
  payoutAmount: payoutAmount,
  payinCurrency: payinCurrency,
  payoutCurrency: payoutCurrency,
);

const _buy = OrderCreateSent(
  type: OrderType.buy,
  amount: FiatAmount(100),
  currency: FiatCurrency.cad,
);

LimitOrder _limitOrder({
  String address = 'bc1qlimit',
  String currencyCode = 'CAD',
  double limitPrice = 90000,
  double fiatAmount = 100,
  LimitOrderStatus status = LimitOrderStatus.active,
}) => LimitOrder(
  id: 'lo-1',
  number: '1',
  fiatAmount: fiatAmount,
  currencyCode: currencyCode,
  limitPrice: limitPrice,
  estimatedBtcAmount: 0.001,
  status: status,
  createdAt: DateTime.utc(2026, 11, 23),
  expiresAt: DateTime.utc(2026, 12, 23),
  address: address,
);

LimitOrderDraft _draft({
  double limitPrice = 90000,
  double fiatAmount = 100,
  FiatCurrency currency = FiatCurrency.cad,
  String address = 'bc1qlimit',
}) => LimitOrderDraft(
  limitPrice: limitPrice,
  fiatAmount: fiatAmount,
  currency: currency,
  address: address,
);

void main() {
  group('orderCreateWindow', () {
    test('is ten minutes before the send', () {
      expect(orderCreateWindow, const Duration(minutes: 10));
    });
  });

  group('findCreatedOrder', () {
    test('an order of the type and amount sent, created in the window, '
        'is found', () {
      for (final order in [
        _created(),
        _created(before: orderCreateWindow),
        _created(before: const Duration(seconds: -30)),
      ]) {
        expect(findCreatedOrder(_buy, _sentAt, [order]), same(order));
      }
    });

    test('an order outside the window is not found', () {
      for (final orders in [
        <Order>[],
        [_created(before: orderCreateWindow + const Duration(seconds: 1))],
        [_created(before: const Duration(minutes: -2))],
      ]) {
        expect(findCreatedOrder(_buy, _sentAt, orders), isNull);
      }
    });

    test('an order of another type is not found', () {
      const sell = OrderCreateSent(
        type: OrderType.sell,
        amount: FiatAmount(100),
        currency: FiatCurrency.cad,
      );
      expect(findCreatedOrder(sell, _sentAt, [_created()]), isNull);
      expect(
        findCreatedOrder(_buy, _sentAt, [
          _order(orderType: OrderType.sell, createdAt: _sentAt),
        ]),
        isNull,
      );
    });

    test('a fiat amount matches to the cent', () {
      expect(
        findCreatedOrder(_buy, _sentAt, [_created(payinAmount: 100.004)]),
        isNotNull,
      );
      expect(
        findCreatedOrder(_buy, _sentAt, [_created(payinAmount: 100.01)]),
        isNull,
      );
      expect(
        findCreatedOrder(_buy, _sentAt, [_created(payinAmount: 101)]),
        isNull,
      );
    });

    test('a bitcoin amount matches to the sat', () {
      const bitcoin = OrderCreateSent(
        type: OrderType.buy,
        amount: BitcoinAmount(0.001),
        currency: FiatCurrency.cad,
      );
      expect(findCreatedOrder(bitcoin, _sentAt, [_created()]), isNotNull);
      expect(
        findCreatedOrder(bitcoin, _sentAt, [
          _created(payoutAmount: 0.00100001),
        ]),
        isNull,
      );
    });

    test('the currency sent tells which side is counted', () {
      // The amount 0.001 matches the bitcoin payout side, not the fiat payin
      // side; sent with CAD it can't be the payout.
      const withoutCurrency = OrderCreateSent(
        type: OrderType.buy,
        amount: FiatAmount(0.001),
      );
      expect(
        findCreatedOrder(withoutCurrency, _sentAt, [_created()]),
        isNotNull,
      );
      const cad = OrderCreateSent(
        type: OrderType.buy,
        amount: FiatAmount(0.001),
        currency: FiatCurrency.cad,
      );
      expect(findCreatedOrder(cad, _sentAt, [_created()]), isNull);
    });

    test('the currency sent must be the side counted, not another', () {
      final usd = _created(payinCurrency: 'USD');
      expect(findCreatedOrder(_buy, _sentAt, [usd]), isNull);
      const withoutCurrency = OrderCreateSent(
        type: OrderType.buy,
        amount: FiatAmount(100),
      );
      expect(findCreatedOrder(withoutCurrency, _sentAt, [usd]), isNotNull);
    });

    test('returns the matching order among others, for a flow re-read', () {
      final match = _created();
      expect(
        findCreatedOrder(_buy, _sentAt, [_created(payinAmount: 101), match]),
        same(match),
      );
      expect(
        findCreatedOrder(_buy, _sentAt, [_created(payinAmount: 101)]),
        isNull,
      );
    });
  });

  group('findCreatedLimitOrder', () {
    test('a matching order in any status is found', () {
      for (final status in LimitOrderStatus.values) {
        final order = _limitOrder(status: status);
        expect(
          findCreatedLimitOrder(_draft(), [order]),
          same(order),
          reason: '$status',
        );
      }
    });

    test('no match in the recent page is not found', () {
      for (final orders in [
        <LimitOrder>[],
        [_limitOrder(address: 'bc1qother')],
        [_limitOrder(currencyCode: 'EUR')],
        [_limitOrder(limitPrice: 89000)],
        [_limitOrder(fiatAmount: 200)],
      ]) {
        expect(findCreatedLimitOrder(_draft(), orders), isNull);
      }
    });

    test('an amount matches to the cent', () {
      expect(
        findCreatedLimitOrder(_draft(), [_limitOrder(limitPrice: 90000.004)]),
        isNotNull,
      );
      expect(
        findCreatedLimitOrder(_draft(), [_limitOrder(limitPrice: 90000.01)]),
        isNull,
      );
      expect(
        findCreatedLimitOrder(_draft(), [_limitOrder(fiatAmount: 100.004)]),
        isNotNull,
      );
      expect(
        findCreatedLimitOrder(_draft(), [_limitOrder(fiatAmount: 100.01)]),
        isNull,
      );
    });

    test('returns the matching order among others, for a flow re-read', () {
      final created = _limitOrder();
      expect(
        findCreatedLimitOrder(_draft(), [
          _limitOrder(address: 'bc1qother'),
          created,
        ]),
        same(created),
      );
    });
  });
}
