import 'package:bb_mobile/core/errors/exchange_errors.dart';
import 'package:bb_mobile/core/exchange/data/datasources/bullbitcoin_api_datasource.dart';
import 'package:bb_mobile/core/exchange/data/datasources/bullbitcoin_api_key_datasource.dart';
import 'package:bb_mobile/core/exchange/data/models/api_key_model.dart';
import 'package:bb_mobile/core/exchange/data/models/order_model.dart';
import 'package:bb_mobile/core/exchange/data/repository/exchange_order_repository_impl.dart';
import 'package:bb_mobile/core/exchange/data/services/exchange_clock_offset.dart';
import 'package:bb_mobile/core/exchange/domain/entity/order.dart';
import 'package:bb_mobile/core/exchange/domain/entity/sepa_payment_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../order_json_fixture.dart';

class _MockApiDatasource extends Mock implements BullbitcoinApiDatasource {}

class _MockApiKeyDatasource extends Mock
    implements BullbitcoinApiKeyDatasource {}

ExchangeApiKeyModel _activeApiKey() => ExchangeApiKeyModel(
  id: 'id',
  key: 'key',
  name: 'name',
  userId: 'user',
  isActive: true,
  createdAt: 0,
  updatedAt: 0,
);

void main() {
  late _MockApiDatasource api;
  late _MockApiKeyDatasource apiKeys;
  late ExchangeClockOffset clockOffset;
  late ExchangeOrderRepositoryImpl repository;

  setUp(() {
    api = _MockApiDatasource();
    apiKeys = _MockApiKeyDatasource();
    clockOffset = ExchangeClockOffset();
    repository = ExchangeOrderRepositoryImpl(
      bullbitcoinApiDatasource: api,
      bullbitcoinApiKeyDatasource: apiKeys,
      isTestnet: false,
      clockOffset: clockOffset,
    );
    when(
      () => apiKeys.get(isTestnet: any(named: 'isTestnet')),
    ).thenAnswer((_) async => _activeApiKey());
  });

  void stubOrders(List<Map<String, dynamic>> json) {
    when(
      () => api.listOrderSummaries(apiKey: any(named: 'apiKey')),
    ).thenAnswer((_) async => json.map(OrderModel.fromJson).toList());
  }

  group('getOrders', () {
    test(
      'one order that cannot be mapped no longer empties the list',
      () async {
        stubOrders([
          orderJsonFixture(orderId: 'good-1'),
          // An unparseable createdAt throws in toEntity, past the JSON layer.
          orderJsonFixture(
            orderId: 'bad-1',
            overrides: const {'createdAt': 'not-a-date'},
          ),
          orderJsonFixture(orderId: 'good-2'),
        ]);

        final orders = await repository.getOrders();

        expect(orders.map((o) => o.orderId), ['good-1', 'good-2']);
      },
    );

    test('an order list containing an Expired order survives intact', () async {
      stubOrders([
        orderJsonFixture(orderId: 'expired-1', orderStatus: 'Expired'),
        orderJsonFixture(orderId: 'good-1'),
        orderJsonFixture(orderId: 'usdt-1', orderType: 'Sell USDT'),
      ]);

      final orders = await repository.getOrders();

      expect(orders.map((o) => o.orderId), ['expired-1', 'good-1', 'usdt-1']);
    });
  });

  group('getOrderByTxId', () {
    test('returns the order whose transaction id matches', () async {
      stubOrders([
        orderJsonFixture(orderId: 'good-1'),
        orderJsonFixture(
          orderId: 'good-2',
          overrides: const {'bitcoinTransactionId': 'txid-2'},
        ),
      ]);

      final order = await repository.getOrderByTxId('txid-2');

      expect(order?.orderId, 'good-2');
    });

    test('returns null when no order matches', () async {
      stubOrders([orderJsonFixture(orderId: 'good-1')]);

      expect(await repository.getOrderByTxId('txid-absent'), isNull);
    });
  });

  group('the withdraw paths keep the original stack trace', () {
    // The use-case logs the trace it catches. If the repository wrapped the
    // failure with a bare `throw`, every report would point at the catch block
    // instead of the call that actually failed.
    void expectTraceReachesTheFailingCall(StackTrace? trace, String frame) {
      expect(trace, isNotNull);
      expect(
        trace.toString(),
        contains(frame),
        reason: 'the trace no longer reaches the throwing call',
      );
    }

    test('placeWithdrawalOrder', () async {
      when(
        () => api.createWithdrawalOrder(
          apiKey: any(named: 'apiKey'),
          fiatAmount: any(named: 'fiatAmount'),
          recipientId: any(named: 'recipientId'),
          securityQuestion: any(named: 'securityQuestion'),
          securityAnswer: any(named: 'securityAnswer'),
        ),
      ).thenAnswer((_) async => throw StateError('datasource blew up'));

      StackTrace? trace;
      try {
        await repository.placeWithdrawalOrder(
          fiatAmount: 100,
          recipientId: 'recipient-1',
        );
        fail('expected the wrapped exception');
      } catch (_, st) {
        trace = st;
      }

      expectTraceReachesTheFailingCall(trace, 'createWithdrawalOrder');
    });

    test('confirmWithdrawOrder', () async {
      when(
        () => api.confirmOrder(
          apiKey: any(named: 'apiKey'),
          orderId: any(named: 'orderId'),
        ),
      ).thenAnswer((_) async => throw StateError('datasource blew up'));

      StackTrace? trace;
      try {
        await repository.confirmWithdrawOrder('order-1');
        fail('expected the wrapped exception');
      } catch (_, st) {
        trace = st;
      }

      expectTraceReachesTheFailingCall(trace, 'confirmOrder');
    });
  });

  group('an inactive confidential sepa payee reaches the caller', () {
    setUpAll(() {
      registerFallbackValue(SepaPaymentProcessor.regular);
    });

    test('placeWithdrawalOrder', () async {
      when(
        () => api.createWithdrawalOrder(
          apiKey: any(named: 'apiKey'),
          fiatAmount: any(named: 'fiatAmount'),
          recipientId: any(named: 'recipientId'),
          paymentProcessor: any(named: 'paymentProcessor'),
          securityQuestion: any(named: 'securityQuestion'),
          securityAnswer: any(named: 'securityAnswer'),
        ),
      ).thenThrow(const BullBitcoinApiConfidentialSepaNotActivatedException());

      await expectLater(
        repository.placeWithdrawalOrder(
          fiatAmount: 100,
          recipientId: 'recipient-1',
          paymentProcessor: SepaPaymentProcessor.confidential,
        ),
        throwsA(isA<BullBitcoinApiConfidentialSepaNotActivatedException>()),
      );
    });
  });

  group('a payout to a recipient is one payment whatever its label', () {
    // sellToRecipient answers "Fiat Payment" for a third party and "Sell
    // Bitcoin" for one of the user's own accounts.
    const toOwnAccount = {
      'payinAmount': 0.001,
      'payinCurrency': 'LBTC',
      'payinMethod': 'Liquid Network',
      'payoutAmount': 100,
      'payoutCurrency': 'EUR',
      'payoutMethod': 'SEPA Transfer (EUR)',
    };

    setUpAll(() {
      registerFallbackValue(const FiatAmount(0));
      registerFallbackValue(OrderBitcoinNetwork.liquid);
      registerFallbackValue(FiatCurrency.eur);
      registerFallbackValue(SepaPaymentProcessor.regular);
    });

    void stubCreatePayOrder(Map<String, dynamic> json) {
      when(
        () => api.createPayOrder(
          apiKey: any(named: 'apiKey'),
          orderAmount: any(named: 'orderAmount'),
          recipientId: any(named: 'recipientId'),
          network: any(named: 'network'),
          paymentDescription: any(named: 'paymentDescription'),
          usePayjoin: any(named: 'usePayjoin'),
        ),
      ).thenAnswer((_) async => OrderModel.fromJson(json));
    }

    Future<FiatPaymentOrder> placePayOrder() => repository.placePayOrder(
      orderAmount: const FiatAmount(100),
      recipientId: 'recipient-1',
      network: OrderBitcoinNetwork.liquid,
    );

    test('placePayOrder reads a third-party Fiat Payment', () async {
      stubCreatePayOrder(
        orderJsonFixture(orderType: 'Fiat Payment', overrides: toOwnAccount),
      );

      expect((await placePayOrder()).orderType, OrderType.fiatPayment);
    });

    test('placePayOrder reads an own-account Sell', () async {
      stubCreatePayOrder(
        orderJsonFixture(orderType: 'Sell Bitcoin', overrides: toOwnAccount),
      );

      final order = await placePayOrder();

      expect(order.orderId, 'order-1');
      expect(order.orderType, OrderType.sell);
      expect(order.payoutMethod, OrderPaymentMethod.sepa);
    });

    test('placePayOrder refuses a Sell to an in-app balance', () async {
      stubCreatePayOrder(
        orderJsonFixture(
          orderType: 'Sell Bitcoin',
          overrides: {...toOwnAccount, 'payoutMethod': 'EUR Balance'},
        ),
      );

      await expectLater(placePayOrder(), throwsException);
    });

    test('refreshPayOrder reads an own-account Sell', () async {
      when(
        () => api.refreshOrder(
          apiKey: any(named: 'apiKey'),
          orderId: any(named: 'orderId'),
        ),
      ).thenAnswer(
        (_) async => OrderModel.fromJson(
          orderJsonFixture(orderType: 'Sell Bitcoin', overrides: toOwnAccount),
        ),
      );

      final order = await repository.refreshPayOrder('order-1');

      expect(order.orderType, OrderType.sell);
    });

    test('placeSellToRecipientOrderV2 reads an own-account Sell', () async {
      when(
        () => api.createSellOrder(
          apiKey: any(named: 'apiKey'),
          fiatCurrency: any(named: 'fiatCurrency'),
          orderAmount: any(named: 'orderAmount'),
          network: any(named: 'network'),
          usePayjoin: any(named: 'usePayjoin'),
          recipientId: any(named: 'recipientId'),
          paymentProcessor: any(named: 'paymentProcessor'),
        ),
      ).thenAnswer(
        (_) async => OrderModel.fromJson(
          orderJsonFixture(orderType: 'Sell Bitcoin', overrides: toOwnAccount),
        ),
      );

      final order = await repository.placeSellToRecipientOrderV2(
        orderAmount: const FiatAmount(100),
        recipientId: 'recipient-1',
        paymentProcessor: SepaPaymentProcessor.regular,
        network: OrderBitcoinNetwork.liquid,
      );

      expect(order.orderType, OrderType.sell);
    });
  });

  group('payjoin is offered on sell and pay only with a correct clock', () {
    const bip21 = 'bitcoin:bc1qexample?amount=0.001&pj=HTTPS://PJ.EXAMPLE/X';

    void deviceAheadBy(Duration ahead) => clockOffset.observe(
      serverTime: DateTime.utc(2026, 7, 1, 12),
      deviceTime: DateTime.utc(2026, 7, 1, 12).add(ahead),
    );

    Future<String?> payjoinOf(String orderType) async {
      stubOrders([
        orderJsonFixture(orderType: orderType, overrides: {'bip21URI': bip21}),
      ]);
      return (await repository.getOrders()).single.payjoinBip21;
    }

    test('a correct clock keeps the sell payjoin', () async {
      deviceAheadBy(const Duration(seconds: 5));

      expect(await payjoinOf('Sell Bitcoin'), bip21);
    });

    test('a clock that is off drops the sell payjoin', () async {
      deviceAheadBy(const Duration(minutes: 30));

      expect(await payjoinOf('Sell Bitcoin'), isNull);
    });

    test('a clock that is off keeps the buy payjoin', () async {
      deviceAheadBy(const Duration(minutes: 30));

      expect(await payjoinOf('Buy Bitcoin'), bip21);
    });
  });

  group('the confirmation deadline follows the device clock', () {
    final serverDeadline = DateTime.parse('2026-07-01T12:10:00.000Z');

    test('a device clock within tolerance keeps the server deadline', () async {
      clockOffset.observe(
        serverTime: DateTime.utc(2026, 7, 1, 12),
        deviceTime: DateTime.utc(2026, 7, 1, 12, 0, 8),
      );
      stubOrders([orderJsonFixture()]);

      final orders = await repository.getOrders();

      expect(orders.single.confirmationDeadline, serverDeadline);
    });

    test(
      'a device clock 30 minutes fast sees the deadline 30 minutes later',
      () async {
        clockOffset.observe(
          serverTime: DateTime.utc(2026, 7, 1, 12),
          deviceTime: DateTime.utc(2026, 7, 1, 12, 30),
        );
        stubOrders([orderJsonFixture()]);

        final order = (await repository.getOrders()).single;

        expect(
          order.confirmationDeadline,
          serverDeadline.add(const Duration(minutes: 30)),
        );
        // Display timestamps are not moved.
        expect(order.createdAt, DateTime.parse('2026-07-01T12:00:00.000Z'));
      },
    );
  });
}
