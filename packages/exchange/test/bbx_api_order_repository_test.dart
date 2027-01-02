import 'dart:convert';
import 'dart:typed_data';

import 'package:exchange/exchange.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';
import 'package:primitives/primitives.dart';

import 'order_json_fixture.dart';
import 'exchange_log_capture.dart';
import 'bbx_api_test_http.dart';

const _rpcError = {
  'error': {'code': -1, 'message': 'rejected for sat@example.com'},
};

const _min = 'GREATER_THAN_OR_EQUAL';
const _max = 'LESS_THAN_OR_EQUAL';

final class _Pages extends FakeBbxHttp {
  final Map<int, List<Object?>> pages;
  final int? failurePage;
  final int failureStatus;

  _Pages(this.pages, {this.failurePage, this.failureStatus = 200});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final page =
        ((options.data as Map)['params'] as Map)['paginator']['page'] as int;
    return ResponseBody.fromString(
      jsonEncode(page == failurePage ? _rpcError : _list(pages[page] ?? [])),
      page == failurePage ? failureStatus : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

const _notActivated = {
  'error': {
    'code': -32603,
    'message': 'Recipient not activated',
    'data': {
      'apiError': {'code': 'ERR_ORD_CSRCP400'},
    },
  },
};

Map<String, Object?> _limit(
  num amount,
  String operator, {
  String currency = 'CAD',
}) => {
  'entity': 'ORDER',
  'code': 'LIMIT_AMOUNT',
  'amount': '$amount',
  'conditionalOperator': operator,
  'currencyCode': currency,
};

Map<String, Object?> _limits(List<(num, String)> limits) => {
  'error': {
    'code': -32000,
    'message': 'No valid payment options available after applying limits',
    'data': {
      'reasons': [
        for (final (amount, operator) in limits)
          {'amount': '5', 'limit': _limit(amount, operator)},
      ],
    },
  },
};

Map<String, Object?> _params(FakeBbxHttp http) =>
    (http.requests.single.data as Map)['params'] as Map<String, Object?>;

Map<String, Object?> _list(List<Object?> elements) => {
  'result': {'elements': elements},
};

ExchangeOrders _repository(FakeBbxHttp http, {bool isTestnet = false}) {
  http.endHistoryAfterFirstPage = true;
  return testExchangeOrders(http, isTestnet: isTestnet);
}

ExchangeOrders _signedOut(FakeBbxHttp http) =>
    testExchangeOrders(http, readApiKey: () async => const Ok(null));

ExchangeOrders _unreadableKey(FakeBbxHttp http) => testExchangeOrders(
  http,
  readApiKey: () async => const Err(ExchangeCredentialReadFailure()),
);

Matcher _fails(Matcher matcher) => isA<Err<dynamic, ExchangeFailure>>().having(
  (r) => r.failure,
  'failure',
  matcher,
);

Matcher _refused(Matcher reason) =>
    isA<WriteRefused<dynamic>>().having((w) => w.reason, 'reason', reason);

T _createdOf<T>(ExchangeWrite<T> write) => switch (write) {
  WriteDone(:final value) => value,
  _ => fail('expected a created order, got $write'),
};

F _failureOf<T, F extends Failure>(Result<T, F> result) => switch (result) {
  Ok() => fail('expected an Err, got Ok'),
  Err(:final failure) => failure,
};

T _valueOf<T, F extends Failure>(Result<T, F> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final failure) => fail('expected an Ok, got ${failure.runtimeType}'),
};

void main() {
  test('history and txid lookup include orders after the first page', () async {
    _Pages pages() => _Pages({
      1: [orderJsonFixture(orderId: 'first')],
      2: [
        orderJsonFixture(
          orderId: 'second',
          overrides: const {'bitcoinTransactionId': 'later-tx'},
        ),
      ],
    });
    expect(
      _valueOf(await _repository(pages()).getOrders()).map((o) => o.orderId),
      ['first', 'second'],
    );
    expect(
      _valueOf(await _repository(pages()).getOrderByTxId('later-tx'))?.orderId,
      'second',
    );
  });

  test(
    'continues after an entirely rejected page and preserves the first id',
    () async {
      final http = _Pages({
        1: [
          {'orderId': 'broken'},
        ],
        2: [orderJsonFixture(orderId: 'one')],
        3: [
          orderJsonFixture(orderId: 'one', orderType: 'Sell Bitcoin'),
          orderJsonFixture(orderId: 'two'),
        ],
      });
      final orders = _valueOf(await _repository(http).getOrders());
      expect(orders.map((o) => o.orderId), ['one', 'two']);
      expect(orders.first, isA<BuyOrder>());
      expect(http.requests, hasLength(4));
    },
  );

  test(
    'a repeated page fails rather than claiming a complete history',
    () async {
      final order = orderJsonFixture();
      final http = _Pages({
        1: [order],
        2: [order],
      });
      expect(
        await _repository(http).getOrders(),
        _fails(isA<ExchangeOrderLoadFailure>()),
      );
    },
  );

  test('a later page failure does not return a partial history', () async {
    final http = _Pages({
      1: [orderJsonFixture()],
    }, failurePage: 2);
    expect(
      await _repository(http).getOrders(),
      _fails(isA<ExchangeOrderLoadFailure>()),
    );
  });

  test('a later 401 remains a session rejection', () async {
    final http = _Pages(
      {
        1: [orderJsonFixture()],
      },
      failurePage: 2,
      failureStatus: 401,
    );
    expect(
      await _repository(http).getOrders(),
      _fails(isA<ExchangeSessionRejectedFailure>()),
    );
  });

  test('the page limit is a failure, not an end of history', () async {
    final http = _Pages({
      for (var page = 1; page <= 1000; page++)
        page: [orderJsonFixture(orderId: 'order-$page')],
    });
    expect(
      await _repository(http).getOrders(),
      _fails(isA<ExchangeOrderLoadFailure>()),
    );
    expect(http.requests, hasLength(1000));
  });

  test('filtering and slicing include later server pages', () async {
    final http = _Pages({
      1: [orderJsonFixture(orderId: 'buy')],
      2: [
        orderJsonFixture(orderId: 'sell-1', orderType: 'Sell Bitcoin'),
        orderJsonFixture(orderId: 'sell-2', orderType: 'Sell Bitcoin'),
      ],
    });
    final orders = _valueOf(
      await _repository(http)
          .getOrders(type: OrderType.sell, offset: 1, limit: 1),
    );
    expect(orders.map((o) => o.orderId), ['sell-2']);
  });

  test('txid absence is uncertain after a rejected row', () async {
    final http = _Pages({
      1: [
        {'orderId': 'broken'},
      ],
    });
    expect(
      await _repository(http).getOrderByTxId('missing'),
      _fails(isA<ExchangeOrderLoadFailure>()),
    );
  });

  group('findCreatedOrder', () {
    const sent = OrderCreateSent(type: OrderType.buy, amount: FiatAmount(100));
    final sentAt = DateTime.utc(2026, 7, 1, 12);

    test(
      'finds a full live match on a later page despite rejected elements',
      () async {
        final http = _Pages({
          1: [
            null,
            orderJsonFixture(orderType: 'Sell Bitcoin', orderId: 'sell'),
          ],
          2: [
            orderJsonFixture(
              overrides: const {'bip21URI': 'bitcoin:synthetic'},
            ),
          ],
        }, failurePage: 3);
        final order = _valueOf(
          await _repository(http).findCreatedOrder(sent, sentAt),
        );
        expect(
          order,
          isA<BuyOrder>().having(
            (o) => o.bip21URI,
            'BIP21',
            'bitcoin:synthetic',
          ),
        );
        expect(http.requests, hasLength(2));
      },
    );

    for (final row in [
      null,
      orderJsonFixture(overrides: const {'createdAt': 'not a date'}),
    ]) {
      test(
        'returns failure on absence after a ${row == null ? 'wire' : 'mapping'} rejection',
        () async {
          final http = _Pages({
            1: [row],
          });
          expect(
            await _repository(http).findCreatedOrder(sent, sentAt),
            _fails(isA<ExchangeOrderLoadFailure>()),
          );
          expect(http.requests, hasLength(2));
        },
      );
    }

    test(
      'proves absence only after reaching the empty page of a clean scan',
      () async {
        final http = _Pages({
          1: [orderJsonFixture(orderType: 'Sell Bitcoin')],
        });
        expect(
          _valueOf(await _repository(http).findCreatedOrder(sent, sentAt)),
          isNull,
        );
        expect(http.requests, hasLength(2));
      },
    );
  });

  test('txid lookup stops on a match before the next page', () async {
    final http = _Pages({
      1: [
        orderJsonFixture(overrides: const {'bitcoinTransactionId': 'target'}),
      ],
    });
    expect(
      _valueOf(await _repository(http).getOrderByTxId('target')),
      isNotNull,
    );
    expect(http.requests, hasLength(1));
  });
  group('getOrder', () {
    test('reads the order through api-orders', () async {
      final http = FakeBbxHttp(
        body: {
          'result': {'element': orderJsonFixture(orderId: 'o-9')},
        },
      );
      final order = _valueOf(
        await _repository(http, isTestnet: true).getOrder('o-9'),
      );

      final request = http.requests.single;
      expect(request.path, '/ak/api-orders');
      expect((request.data as Map)['method'], 'getOrderSummary');
      expect((request.data as Map)['params'], {'orderId': 'o-9'});
      expect(order, isA<BuyOrder>());
      expect(order.orderId, 'o-9');
      expect(order.isTestnet, isTrue);
    });

    test(
      'no stored key is ExchangeNotAuthenticatedFailure, without a request',
      () async {
        final http = FakeBbxHttp();
        expect(
          await _signedOut(http).getOrder('o-1'),
          _fails(isA<ExchangeNotAuthenticatedFailure>()),
        );
        expect(http.requests, isEmpty);
      },
    );

    test('an unreadable key is a credential failure', () async {
      expect(
        await _unreadableKey(FakeBbxHttp()).getOrder('o-1'),
        _fails(isA<ExchangeCredentialReadFailure>()),
      );
    });

    test('every transport failure has an explicit answer', () async {
      for (final (http, matcher) in [
        (
          FakeBbxHttp(status: 503, body: const {}),
          isA<ExchangeOrderLoadFailure>(),
        ),
        (
          FakeBbxHttp(error: DioExceptionType.badCertificate),
          isA<ExchangeOrderLoadFailure>(),
        ),
        (
          FakeBbxHttp(error: DioExceptionType.cancel),
          isA<ExchangeOrderLoadFailure>(),
        ),
        (
          FakeBbxHttp(error: DioExceptionType.connectionError),
          isA<ExchangeNetworkFailure>(),
        ),
        (
          FakeBbxHttp(error: DioExceptionType.receiveTimeout),
          isA<ExchangeNetworkFailure>(),
        ),
      ]) {
        expect(await _repository(http).getOrder('o-1'), _fails(matcher));
      }
    });

    test(
      'malformed or missing order details are not a retryable load failure',
      () async {
        for (final http in [
          FakeBbxHttp(
            body: {
              'result': {'orderId': 'o-1'},
            },
          ),
          FakeBbxHttp(status: 404, body: const {}),
        ]) {
          expect(
            await _repository(http).getOrder('o-1'),
            _fails(isA<ExchangeUnexpectedFailure>()),
          );
        }
      },
    );

    test('a JSON-RPC rejection omits its message', () async {
      expect(
        await _repository(FakeBbxHttp(body: _rpcError)).getOrder('o-1'),
        _fails(
          isA<ExchangeOrderRejectedFailure>().having(
            (e) => e.toString(),
            'diagnostics',
            isNot(contains('sat@example.com')),
          ),
        ),
      );
    });
  });

  group('refresh', () {
    FakeBbxHttp refreshed(String orderType) =>
        FakeBbxHttp(body: {'result': orderJsonFixture(orderType: orderType)});

    test('refreshBuyOrder asks api-orders to refresh the order', () async {
      final http = refreshed('Buy Bitcoin');
      final order = _valueOf(
        await _repository(http).refreshBuyOrder('order-1'),
      );

      final request = http.requests.single;
      expect((request.data as Map)['method'], 'refreshOrderSummary');
      expect((request.data as Map)['params'], {'orderId': 'order-1'});
      expect(order.orderId, 'order-1');
    });

    test('refreshSellOrder and refreshPayOrder return their types', () async {
      expect(
        _valueOf(
          await _repository(refreshed('Sell Bitcoin')).refreshSellOrder('o'),
        ),
        isA<SellOrder>(),
      );
      expect(
        _valueOf(
          await _repository(refreshed('Fiat Payment')).refreshPayOrder('o'),
        ),
        isA<FiatPaymentOrder>(),
      );
    });

    test('another order type returns a load failure', () async {
      expect(
        await _repository(refreshed('Sell Bitcoin')).refreshBuyOrder('o'),
        _fails(isA<ExchangeOrderLoadFailure>()),
      );
      expect(
        await _repository(refreshed('Buy Bitcoin')).refreshSellOrder('o'),
        _fails(isA<ExchangeOrderLoadFailure>()),
      );
      expect(
        await _repository(refreshed('Buy Bitcoin')).refreshPayOrder('o'),
        _fails(isA<ExchangeOrderLoadFailure>()),
      );
    });

    test('no stored key is ExchangeNotAuthenticatedFailure', () async {
      expect(
        await _signedOut(FakeBbxHttp()).refreshPayOrder('o'),
        _fails(isA<ExchangeNotAuthenticatedFailure>()),
      );
    });

    test('an unreadable key is a credential failure', () async {
      expect(
        await _unreadableKey(FakeBbxHttp()).refreshBuyOrder('o'),
        _fails(isA<ExchangeCredentialReadFailure>()),
      );
    });
  });

  group('getOrders', () {
    test(
      'order history hides server identifiers and invalid dates from logs',
      () async {
        final capture = await captureExchangeLogs();
        final http = FakeBbxHttp(
          body: _list([
            orderJsonFixture(orderId: 'good-order'),
            orderJsonFixture(
              orderId: 'fixture-sensitive-order-id',
              overrides: const {'createdAt': 'fixture-sensitive-date'},
            ),
          ]),
        );

        final orders = _valueOf(await _repository(http).getOrders());

        expect(orders.map((order) => order.orderId), ['good-order']);
        expect(capture.reporter.errors, [
          ('Error mapping exchange order', 'FormatException'),
        ]);
        final logs = (await capture.logger.readLogs()).join('\n');
        expect(logs, contains('Error mapping exchange order'));
        expect(logs, isNot(contains('fixture-sensitive-order-id')));
        expect(logs, isNot(contains('fixture-sensitive-date')));
      },
    );

    test('maps the history, dropping what cannot be read', () async {
      final http = FakeBbxHttp(
        body: _list([
          orderJsonFixture(orderId: 'buy'),
          orderJsonFixture(orderId: 'sell', orderType: 'Sell Bitcoin'),
          orderJsonFixture(orderId: 'gold', orderType: 'Buy Gold Bars'),
          {'orderId': 'broken'},
          orderJsonFixture(
            orderId: 'bad-date',
            overrides: const {'createdAt': 'x'},
          ),
        ]),
      );
      final orders = _valueOf(await _repository(http).getOrders());

      expect((http.requests.first.data as Map)['params'], {
        'sortBy': {'id': 'createdAt', 'sort': 'desc'},
        'paginator': {'page': 1, 'pageSize': 50},
      });
      expect([for (final o in orders) o.orderId], ['buy', 'sell', 'gold']);
    });

    test('keeps orders with an Expired status or the Sell USDT type', () async {
      final orders = _valueOf(
        await _repository(
          FakeBbxHttp(
            body: _list([
              orderJsonFixture(orderId: 'expired-1', orderStatus: 'Expired'),
              orderJsonFixture(orderId: 'good-1'),
              orderJsonFixture(orderId: 'usdt-1', orderType: 'Sell USDT'),
            ]),
          ),
        ).getOrders(),
      );

      expect(
        [for (final o in orders) o.orderId],
        ['expired-1', 'good-1', 'usdt-1'],
      );
    });

    test('filters by type and pages locally', () async {
      FakeBbxHttp history() => FakeBbxHttp(
        body: _list([
          for (var i = 0; i < 4; i++) orderJsonFixture(orderId: 'buy-$i'),
          orderJsonFixture(orderId: 'sell', orderType: 'Sell Bitcoin'),
          orderJsonFixture(orderId: 'gold', orderType: 'Buy Gold Bars'),
        ]),
      );
      expect(
        [
          for (final o in _valueOf(
            await _repository(history()).getOrders(type: OrderType.sell),
          ))
            o.orderId,
        ],
        ['sell'],
      );
      expect(
        [
          for (final o in _valueOf(
            await _repository(history()).getOrders(type: OrderType.unknown),
          ))
            o.orderId,
        ],
        ['gold'],
      );
      expect(
        [
          for (final o in _valueOf(
            await _repository(history())
                .getOrders(type: OrderType.buy, offset: 1, limit: 2),
          ))
            o.orderId,
        ],
        ['buy-1', 'buy-2'],
      );
      expect(
        _valueOf(await _repository(history()).getOrders(offset: 10)),
        isEmpty,
      );
    });

    test('missing elements are a load failure', () async {
      expect(
        _failureOf(
          await _repository(FakeBbxHttp(body: {'result': <String, Object?>{}}))
              .getOrders(),
        ),
        isA<ExchangeOrderLoadFailure>(),
      );
    });

    test('no stored key is an empty history, without a request', () async {
      final http = FakeBbxHttp();
      expect(_valueOf(await _signedOut(http).getOrders()), isEmpty);
      expect(http.requests, isEmpty);
    });

    test('an unreadable key is a credential failure', () async {
      expect(
        _failureOf(await _unreadableKey(FakeBbxHttp()).getOrders()),
        isA<ExchangeCredentialReadFailure>(),
      );
    });

    for (final (name, http) in [
      ('a JSON-RPC error', () => FakeBbxHttp(body: _rpcError)),
      ('no result', () => FakeBbxHttp(body: {'result': null})),
      ('a 503', () => FakeBbxHttp(status: 503, body: const {})),
      (
        'a timeout',
        () => FakeBbxHttp(error: DioExceptionType.connectionTimeout),
      ),
    ]) {
      test('$name is a load failure', () async {
        expect(
          _failureOf(await _repository(http()).getOrders()),
          isA<ExchangeOrderLoadFailure>(),
        );
      });
    }
  });

  group('getOrderByTxId', () {
    FakeBbxHttp history() => FakeBbxHttp(
      body: _list([
        orderJsonFixture(
          orderId: 'onchain',
          overrides: const {'bitcoinTransactionId': 'btc-tx'},
        ),
        orderJsonFixture(
          orderId: 'payjoin',
          orderType: 'Sell Bitcoin',
          overrides: const {
            'bitcoinTransactionId': 'original',
            'payjoinDetails': {'txid': 'pj-tx'},
          },
        ),
      ]),
    );

    test('finds an order by its own or its payjoin txid', () async {
      expect(
        _valueOf(await _repository(history()).getOrderByTxId('btc-tx'))
            ?.orderId,
        'onchain',
      );
      final payjoin = _valueOf(
        await _repository(history()).getOrderByTxId('pj-tx'),
      );
      expect(payjoin, isA<SellOrder>());
      expect(payjoin?.orderId, 'payjoin');
    });

    test('no match is Ok(null)', () async {
      expect(
        _valueOf(await _repository(history()).getOrderByTxId('other')),
        isNull,
      );
    });

    test('no stored key is Ok(null)', () async {
      expect(
        _valueOf(await _signedOut(FakeBbxHttp()).getOrderByTxId('btc-tx')),
        isNull,
      );
    });

    test('an unreadable key is a credential failure', () async {
      expect(
        _failureOf(await _unreadableKey(FakeBbxHttp()).getOrderByTxId('x')),
        isA<ExchangeCredentialReadFailure>(),
      );
    });

    test('a JSON-RPC error is a load failure', () async {
      expect(
        _failureOf(
          await _repository(FakeBbxHttp(body: _rpcError)).getOrderByTxId('x'),
        ),
        isA<ExchangeOrderLoadFailure>(),
      );
    });

    test('an unmappable match is a load failure', () async {
      final http = FakeBbxHttp(
        body: _list([
          orderJsonFixture(
            overrides: const {'createdAt': 'x', 'bitcoinTransactionId': 't'},
          ),
        ]),
      );
      expect(
        _failureOf(await _repository(http).getOrderByTxId('t')),
        isA<ExchangeOrderLoadFailure>(),
      );
    });
  });

  group('canReceiveAtLightningAddress', () {
    Future<Result<bool, ExchangeFailure>> ask(FakeBbxHttp http) => _repository(
      http,
    ).canReceiveAtLightningAddress('alan@example.com', orderId: 'order-1');

    test('is what the exchange answers', () async {
      final http = FakeBbxHttp(
        body: {
          'result': {
            'result': {'isValid': true},
          },
        },
      );
      expect(await ask(http), const Ok<bool, ExchangeFailure>(true));
      expect(_params(http), {
        'lnPayAddress': 'alan@example.com',
        'orderId': 'order-1',
      });
      expect(
        await ask(
          FakeBbxHttp(
            body: {
              'error': {'code': -1, 'message': 'Invalid lnurlp address'},
            },
          ),
        ),
        const Ok<bool, ExchangeFailure>(false),
      );
    });

    test('is unknown when the exchange cannot be reached', () async {
      expect(
        await ask(FakeBbxHttp(status: 500, body: '')),
        isA<Err<bool, ExchangeFailure>>(),
      );
    });
  });

  group('placeBuyOrder', () {
    FakeBbxHttp created() => FakeBbxHttp(body: {'result': orderJsonFixture()});

    test('sends the address and the fiat amount', () async {
      final http = created();
      final order = _createdOf(
        await _repository(http, isTestnet: true).placeBuyOrder(
          toAddress: 'lq1address',
          orderAmount: const FiatAmount(5),
          currency: FiatCurrency.cad,
          network: BtcNetwork.liquid,
          isOwner: true,
        ),
      );

      final request = http.requests.single;
      expect(request.path, '/ak/api-orders');
      expect((request.data as Map)['method'], 'createOrderBuy');
      expect(_params(http), {
        'fiatCurrency': 'CAD',
        'network': 'liquid',
        'isOwner': true,
        'address': 'lq1address',
        'fiatAmount': 5.0,
      });
      expect(order.orderId, 'order-1');
      expect(order.isTestnet, isTrue);
    });

    test('a payjoin buy sends the bip21URI instead of the address', () async {
      final http = created();
      expect(
        await _repository(http).placeBuyOrder(
          toAddress: 'bc1address',
          orderAmount: const BitcoinAmount(0.001),
          currency: FiatCurrency.eur,
          network: BtcNetwork.bitcoin,
          isOwner: false,
          payjoinBip21: 'bitcoin:bc1address?pj=https://payjo.in/s',
        ),
        isA<WriteDone<BuyOrder>>(),
      );
      expect(_params(http), {
        'fiatCurrency': 'EUR',
        'network': 'bitcoin',
        'isOwner': false,
        'bip21URI': 'bitcoin:bc1address?pj=https://payjo.in/s',
        'bitcoinAmount': 0.001,
      });
    });

    test('an invoice is sent as the invoice, never as the address', () async {
      final http = created();
      _createdOf(
        await _repository(http).placeBuyOrder(
          toAddress: 'lnbc1invoice',
          toInvoice: true,
          orderAmount: const BitcoinAmount(0.001),
          currency: FiatCurrency.cad,
          network: BtcNetwork.lightning,
          isOwner: true,
        ),
      );
      expect(_params(http), {
        'fiatCurrency': 'CAD',
        'network': 'lightning',
        'isOwner': true,
        'invoice': 'lnbc1invoice',
        'bitcoinAmount': 0.001,
      });
    });

    Future<ExchangeWrite<BuyOrder>> buy(FakeBbxHttp http) =>
        _repository(http).placeBuyOrder(
          toAddress: 'bc1address',
          orderAmount: const FiatAmount(5),
          currency: FiatCurrency.cad,
          network: BtcNetwork.bitcoin,
          isOwner: true,
        );

    test('aggregate minimums are the lowest minimum', () async {
      expect(
        await buy(FakeBbxHttp(body: _limits([(20, _min), (50, _min)]))),
        _refused(
          isA<ExchangeRefusal>().having(
            (r) => r.orderLimit,
            'orderLimit',
            const ExchangeOrderLimit(
              ExchangeOrderAmountBound.minimum,
              20,
              'CAD',
            ),
          ),
        ),
      );
    });

    test('aggregate maximums are the highest maximum', () async {
      expect(
        await buy(FakeBbxHttp(body: _limits([(1000, _max), (3000, _max)]))),
        _refused(
          isA<ExchangeRefusal>().having(
            (r) => r.orderLimit,
            'orderLimit',
            const ExchangeOrderLimit(
              ExchangeOrderAmountBound.maximum,
              3000,
              'CAD',
            ),
          ),
        ),
      );
    });

    test('mixed limits are refused without exposing the message', () async {
      expect(
        await buy(FakeBbxHttp(body: _limits([(20, _min), (50, _max)]))),
        _refused(
          isA<ExchangeRefusal>().having((r) => r.orderLimit, 'limit', isNull),
        ),
      );
    });

    test(
      'a lost connection is an unknown outcome: the order may exist',
      () async {
        expect(
          await buy(FakeBbxHttp(error: DioExceptionType.connectionError)),
          isA<WriteOutcomeUnknown<BuyOrder>>(),
        );
      },
    );

    test('a single reason.limit is the minimum failure', () async {
      expect(
        await buy(
          FakeBbxHttp(
            body: {
              'error': {
                'message': 'Amount too low',
                'data': {
                  'reason': {'limit': _limit(0.0001, _min, currency: 'BTC')},
                },
              },
            },
          ),
        ),
        _refused(
          isA<ExchangeRefusal>().having(
            (r) => r.orderLimit,
            'orderLimit',
            const ExchangeOrderLimit(
              ExchangeOrderAmountBound.minimum,
              0.0001,
              'BTC',
            ),
          ),
        ),
      );
    });

    test('a decimal aggregate maximum is kept', () async {
      expect(
        await buy(FakeBbxHttp(body: _limits([(1000, _max), (2500.5, _max)]))),
        _refused(
          isA<ExchangeRefusal>()
              .having(
                (r) => r.orderLimit?.bound,
                'bound',
                ExchangeOrderAmountBound.maximum,
              )
              .having((r) => r.orderLimit?.amount, 'amount', 2500.5),
        ),
      );
    });

    final unusableLimits = <String, Map<String, Object?>>{
      'mixed currencies': {
        'error': {
          'message': 'No valid payment options available after applying limits',
          'data': {
            'reasons': [
              {'limit': _limit(20, _min)},
              {'limit': _limit(0.0002, _min, currency: 'BTC')},
            ],
          },
        },
      },
      'an empty reasons array': {
        'error': {
          'message': 'No valid payment options available after applying limits',
          'data': {
            'reasons': <Object?>[],
            'details': <Object?>[null, null],
          },
        },
        'result': null,
      },
      'reasons without limits': {
        'error': {
          'message': 'No valid payment options available after applying limits',
          'data': {
            'reasons': [
              {'accessDescription': 'e-Transfer'},
              {'amount': '5'},
            ],
            'details': <Object?>[null],
          },
        },
      },
      'data without a reason': {
        'error': {
          'message': 'Order could not be created',
          'data': {
            'details': <Object?>[null, null],
          },
        },
        'result': null,
      },
      'an unrecognized error': {
        'error': {'message': 'Something else went wrong', 'data': null},
        'result': null,
      },
      'an error without a message': {'error': <String, Object?>{}},
    };
    for (final MapEntry(key: name, value: body) in unusableLimits.entries) {
      test('$name is a refusal without an amount bound', () async {
        expect(
          await buy(FakeBbxHttp(body: body)),
          _refused(
            isA<ExchangeRefusal>().having((r) => r.orderLimit, 'limit', isNull),
          ),
        );
      });
    }

    test('an inactive virtual payee is a refusal naming it', () async {
      expect(
        await buy(FakeBbxHttp(body: _notActivated)),
        _refused(
          isA<ExchangeRefusal>().having((r) => r.payeeInactive, 'payee', true),
        ),
      );
    });

    test('no stored key is not sent (signed out), without a request', () async {
      final http = FakeBbxHttp();
      expect(
        await _signedOut(http).placeBuyOrder(
          toAddress: 'bc1address',
          orderAmount: const FiatAmount(5),
          currency: FiatCurrency.cad,
          network: BtcNetwork.bitcoin,
          isOwner: true,
        ),
        isA<WriteNotSent<dynamic>>().having(
          (w) => w.reason,
          'reason',
          ExchangeNotSentReason.signedOut,
        ),
      );
      expect(http.requests, isEmpty);
    });

    test('an unreadable key is not sent', () async {
      expect(
        await _unreadableKey(FakeBbxHttp()).placeBuyOrder(
          toAddress: 'bc1address',
          orderAmount: const FiatAmount(5),
          currency: FiatCurrency.cad,
          network: BtcNetwork.bitcoin,
          isOwner: true,
        ),
        isA<WriteNotSent<dynamic>>().having(
          (w) => w.reason,
          'reason',
          ExchangeNotSentReason.credentialUnavailable,
        ),
      );
    });
  });

  group('placeSellOrder', () {
    Future<ExchangeWrite<SellOrder>> sell(
      FakeBbxHttp http, {
      bool usePayjoin = false,
    }) => _repository(http).placeSellOrder(
      orderAmount: const FiatAmount(100),
      currency: FiatCurrency.eur,
      network: BtcNetwork.bitcoin,
      usePayjoin: usePayjoin,
    );

    FakeBbxHttp created() => FakeBbxHttp(
      body: {'result': orderJsonFixture(orderType: 'Sell Bitcoin')},
    );

    test('sends sellToBalance without usePayjoin when false', () async {
      final http = created();
      expect(_createdOf(await sell(http)), isA<SellOrder>());
      expect((http.requests.single.data as Map)['method'], 'sellToBalance');
      expect(_params(http), {
        'fiatCurrency': 'EUR',
        'bitcoinNetwork': 'bitcoin',
        'fiatAmount': 100.0,
      });
    });

    test('sends usePayjoin when true', () async {
      final http = created();
      await sell(http, usePayjoin: true);
      expect(_params(http), {
        'fiatCurrency': 'EUR',
        'bitcoinNetwork': 'bitcoin',
        'usePayjoin': true,
        'fiatAmount': 100.0,
      });
    });

    test('a single minimum limit is a refusal naming it', () async {
      expect(
        await sell(
          FakeBbxHttp(
            body: {
              'error': {
                'code': -32000,
                'data': {
                  'reason': {'limit': _limit(10, _min, currency: 'EUR')},
                },
              },
            },
          ),
        ),
        _refused(
          isA<ExchangeRefusal>().having(
            (r) => r.orderLimit,
            'orderLimit',
            const ExchangeOrderLimit(
              ExchangeOrderAmountBound.minimum,
              10,
              'EUR',
            ),
          ),
        ),
      );
    });

    test('another order type is an unknown outcome: an order exists', () async {
      expect(
        await sell(FakeBbxHttp(body: {'result': orderJsonFixture()})),
        isA<WriteOutcomeUnknown<SellOrder>>(),
      );
    });
  });

  group('placePayOrder', () {
    Future<ExchangeWrite<FiatPaymentOrder>> pay(
      FakeBbxHttp http, {
      SepaPaymentProcessor? processor,
      String? description,
      bool usePayjoin = false,
      OrderAmount amount = const BitcoinAmount(0.001),
    }) => _repository(http).placePayOrder(
      orderAmount: amount,
      recipientId: 'r-1',
      network: BtcNetwork.bitcoin,
      paymentDescription: description,
      paymentProcessor: processor,
      usePayjoin: usePayjoin,
    );

    FakeBbxHttp created() => FakeBbxHttp(
      body: {'result': orderJsonFixture(orderType: 'Fiat Payment')},
    );

    for (final (processor, wire) in [
      (SepaPaymentProcessor.regular, 'REGULAR_SEPA'),
      (SepaPaymentProcessor.confidential, 'CONFIDENTIAL_SEPA'),
    ]) {
      test('sends the ${processor.name} processor and payjoin', () async {
        final http = created();
        expect(
          _createdOf(await pay(http, processor: processor, usePayjoin: true)),
          isA<FiatPaymentOrder>(),
        );
        expect((http.requests.single.data as Map)['method'], 'sellToRecipient');
        expect(_params(http), {
          'recipientId': 'r-1',
          'paymentProcessor': wire,
          'bitcoinNetwork': 'bitcoin',
          'usePayjoin': true,
          'bitcoinAmount': 0.001,
        });
      });
    }

    test('sends a description, and never an empty one', () async {
      final http = created();
      await pay(http, description: 'rent', amount: const FiatAmount(20));
      expect(_params(http), {
        'recipientId': 'r-1',
        'bitcoinNetwork': 'bitcoin',
        'fiatAmount': 20.0,
        'paymentDescription': 'rent',
      });

      final empty = created();
      await pay(empty, description: '');
      expect(_params(empty), {
        'recipientId': 'r-1',
        'bitcoinNetwork': 'bitcoin',
        'bitcoinAmount': 0.001,
      });
    });

    test('an inactive virtual payee is a refusal naming it', () async {
      expect(
        await pay(
          FakeBbxHttp(body: _notActivated),
          processor: SepaPaymentProcessor.confidential,
        ),
        _refused(
          isA<ExchangeRefusal>().having(
            (r) => r.payeeInactive,
            'payeeInactive',
            true,
          ),
        ),
      );
    });

    test('other refusals keep only their codes in results and logs', () async {
      final capture = await captureExchangeLogs();
      expect(
        await pay(
          FakeBbxHttp(
            body: {
              'error': {
                'code': -32603,
                'message': 'Account details must stay out',
                'data': {
                  'apiError': {
                    'code': 'ERR_ORD_PO404',
                    'message': 'Account details must stay out',
                    'requestId': '60bc664d1f3a4c0e9b7d2a5e8c1f4b3d:0',
                  },
                },
              },
            },
          ),
        ),
        _refused(
          isA<ExchangeRefusal>()
              .having((e) => e.apiCode, 'apiCode', 'ERR_ORD_PO404')
              .having((e) => e.rpcCode, 'rpcCode', -32603)
              .having(
                (e) => e.toString(),
                'text',
                isNot(contains('Account details')),
              ),
        ),
      );
      final logs = (await capture.logger.readLogs()).join('\n');
      expect(logs, contains('apiCode: ERR_ORD_PO404'));
      expect(logs, contains('BbxRpcFailure(code: -32603'));
      expect(logs, contains('requestId=60bc664d1f3a4c0e9b7d2a5e8c1f4b3d:0'));
      expect(logs, isNot(contains('Account details')));
    });

    test('a maximum limit is a refusal naming it', () async {
      expect(
        await pay(FakeBbxHttp(body: _limits([(500, _max)]))),
        _refused(
          isA<ExchangeRefusal>()
              .having(
                (r) => r.orderLimit?.bound,
                'bound',
                ExchangeOrderAmountBound.maximum,
              )
              .having((r) => r.orderLimit?.amount, 'maxAmount', 500),
        ),
      );
    });
  });

  group('placeWithdrawalOrder', () {
    Future<ExchangeWrite<WithdrawOrder>> withdraw(
      FakeBbxHttp http, {
      SepaPaymentProcessor? processor,
      String? question,
      String? answer,
    }) => _repository(http).placeWithdrawalOrder(
      fiatAmount: 50,
      recipientId: 'r-2',
      paymentProcessor: processor,
      securityQuestion: question,
      securityAnswer: answer,
    );

    FakeBbxHttp created() =>
        FakeBbxHttp(body: {'result': orderJsonFixture(orderType: 'Withdraw')});

    test('sends the amount, recipient and processor', () async {
      final http = created();
      expect(
        _createdOf(
          await withdraw(http, processor: SepaPaymentProcessor.confidential),
        ),
        isA<WithdrawOrder>(),
      );
      expect(
        (http.requests.single.data as Map)['method'],
        'createWithdrawalOrder',
      );
      expect(_params(http), {
        'fiatAmount': 50.0,
        'recipientId': 'r-2',
        'paymentProcessor': 'CONFIDENTIAL_SEPA',
      });
    });

    test('sends the Interac security details', () async {
      final http = created();
      await withdraw(http, question: 'q', answer: 'a');
      expect(_params(http), {
        'fiatAmount': 50.0,
        'recipientId': 'r-2',
        'paymentProcessorData': {
          'securityQuestion': 'q',
          'securityAnswer': 'a',
        },
      });
    });

    test('limits and an inactive payee are refusals naming them', () async {
      expect(
        await withdraw(FakeBbxHttp(body: _limits([(20, _min)]))),
        _refused(
          isA<ExchangeRefusal>().having(
            (r) => r.orderLimit?.bound,
            'bound',
            ExchangeOrderAmountBound.minimum,
          ),
        ),
      );
      expect(
        await withdraw(FakeBbxHttp(body: _limits([(20, _max)]))),
        _refused(
          isA<ExchangeRefusal>().having(
            (r) => r.orderLimit?.bound,
            'bound',
            ExchangeOrderAmountBound.maximum,
          ),
        ),
      );
      expect(
        await withdraw(FakeBbxHttp(body: _notActivated)),
        _refused(
          isA<ExchangeRefusal>().having(
            (r) => r.payeeInactive,
            'payeeInactive',
            true,
          ),
        ),
      );
    });

    test('other failures drop the error', () async {
      expect(
        await withdraw(
          FakeBbxHttp(body: _rpcError),
          question: 'q',
          answer: 'secret',
        ),
        _refused(
          isA<ExchangeRefusal>().having(
            (r) => r.toString(),
            'text',
            isNot(contains('secret')),
          ),
        ),
      );
    });
  });

  group('confirm and accelerate', () {
    T done<T>(ExchangeWrite<T> write) => switch (write) {
      WriteDone(:final value) => value,
      _ => fail('Unexpected write result: $write'),
    };

    test('confirmBuyOrder confirms the order summary', () async {
      final http = FakeBbxHttp(body: {'result': orderJsonFixture()});
      final order = done(await _repository(http).confirmBuyOrder('order-1'));
      expect(
        (http.requests.single.data as Map)['method'],
        'confirmOrderSummary',
      );
      expect(_params(http), {'orderId': 'order-1'});
      expect(order.orderId, 'order-1');
    });

    test('confirmWithdrawOrder returns the withdraw order', () async {
      final http = FakeBbxHttp(
        body: {'result': orderJsonFixture(orderType: 'Withdraw')},
      );
      expect(
        done(await _repository(http).confirmWithdrawOrder('order-1')),
        isA<WithdrawOrder>(),
      );
      expect(_params(http), {'orderId': 'order-1'});
    });

    test('accelerateBuyOrder unbatches and expresses the order', () async {
      final http = FakeBbxHttp(body: {'result': orderJsonFixture()});
      expect(
        done(await _repository(http).accelerateBuyOrder('order-1')),
        isA<BuyOrder>(),
      );
      expect(
        (http.requests.single.data as Map)['method'],
        'unbatchAndExpressOrder',
      );
      expect(_params(http), {'orderId': 'order-1'});
    });

    test('cancelOrder cancels the order summary, whatever its type', () async {
      final http = FakeBbxHttp(
        body: {'result': orderJsonFixture(orderType: 'Sell Bitcoin')},
      );
      expect(
        done(await _repository(http).cancelOrder('order-1')),
        isA<SellOrder>(),
      );
      expect(
        (http.requests.single.data as Map)['method'],
        'cancelOrderSummary',
      );
      expect(_params(http), {'orderId': 'order-1'});
    });

    test(
      'changeBuyPayout pays an invoice, or an address of its owner',
      () async {
        final http = FakeBbxHttp(body: {'result': orderJsonFixture()});
        final _ = await _repository(http).changeBuyPayout(
          'order-1',
          network: BtcNetwork.lightning,
          destination: 'lnbc1',
          isInvoice: true,
        );
        expect(_params(http), {
          'orderId': 'order-1',
          'network': 'lightning',
          'isOwner': true,
          'invoice': 'lnbc1',
        });
        final other = FakeBbxHttp(body: {'result': orderJsonFixture()});
        final _ = await _repository(other).changeBuyPayout(
          'order-1',
          network: BtcNetwork.bitcoin,
          destination: 'bc1q',
          ownerName: 'Ana Mora',
        );
        expect(_params(other), {
          'orderId': 'order-1',
          'network': 'bitcoin',
          'isOwner': false,
          'address': 'bc1q',
          'ownerFullName': 'Ana Mora',
        });
      },
    );

    test('another order type is an unknown outcome, not a failure', () async {
      final http = FakeBbxHttp(body: {'result': orderJsonFixture()});
      expect(
        await _repository(http).confirmWithdrawOrder('order-1'),
        isA<WriteOutcomeUnknown<WithdrawOrder>>(),
      );
    });

    final calls =
        <String, Future<ExchangeWrite<Order>> Function(ExchangeOrders)>{
          'confirmBuyOrder': (r) => r.confirmBuyOrder('o'),
          'confirmWithdrawOrder': (r) => r.confirmWithdrawOrder('o'),
          'accelerateBuyOrder': (r) => r.accelerateBuyOrder('o'),
          'cancelOrder': (r) => r.cancelOrder('o'),
          'changeBuyPayout': (r) => r.changeBuyPayout(
            'o',
            network: BtcNetwork.liquid,
            destination: 'lq1',
          ),
        };

    for (final MapEntry(key: name, value: call) in calls.entries) {
      test('$name: a JSON-RPC rejection keeps only its codes', () async {
        expect(
          await call(_repository(FakeBbxHttp(body: _rpcError))),
          isA<WriteRefused<Order>>()
              .having((w) => w.reason.rpcCode, 'rpcCode', -1)
              .having(
                (w) => w.reason.toString(),
                'diagnostics',
                isNot(contains('sat@example.com')),
              ),
        );
      });

      test('$name: a timeout after sending is an unknown outcome', () async {
        expect(
          await call(
            _repository(FakeBbxHttp(error: DioExceptionType.receiveTimeout)),
          ),
          isA<WriteOutcomeUnknown<Order>>(),
        );
      });

      test('$name: a connect timeout was not sent', () async {
        expect(
          await call(
            _repository(FakeBbxHttp(error: DioExceptionType.connectionTimeout)),
          ),
          isA<WriteNotSent<Order>>().having(
            (w) => w.reason,
            'reason',
            ExchangeNotSentReason.unreachable,
          ),
        );
      });

      test('$name: an unreadable reply is an unknown outcome', () async {
        expect(
          await call(_repository(FakeBbxHttp(body: {'result': null}))),
          isA<WriteOutcomeUnknown<Order>>(),
        );
      });

      test('$name: an HTTP 401 is a rejected session', () async {
        expect(
          await call(_repository(FakeBbxHttp(status: 401, body: const {}))),
          isA<WriteSessionRejected<Order>>(),
        );
      });

      test('$name: no stored key was not sent', () async {
        expect(
          await call(_signedOut(FakeBbxHttp())),
          isA<WriteNotSent<Order>>().having(
            (w) => w.reason,
            'reason',
            ExchangeNotSentReason.signedOut,
          ),
        );
      });
    }

    test(
      'a limit error on confirm is a refusal, not an amount failure',
      () async {
        expect(
          await _repository(FakeBbxHttp(body: _limits([(20, _min)])))
              .confirmBuyOrder('o'),
          isA<WriteRefused<BuyOrder>>(),
        );
      },
    );
  });

  group('createDca', () {
    const dca = {
      'userId': 'u-1',
      'userNbr': 7,
      'amountStr': '25.5',
      'currencyCode': 'CAD',
      'recurringFrequency': 'WEEKLY',
      'recipientType': 'OUT_LIQUID_ADDRESS',
      'nextRunAt': '2026-11-27T00:00:00Z',
      'createdAt': '2026-11-20T00:00:00Z',
      'address': 'lq1address',
    };

    Future<ExchangeWrite<Dca>> create(
      FakeBbxHttp http, {
      DcaBuyFrequency frequency = DcaBuyFrequency.weekly,
      BtcNetwork network = BtcNetwork.liquid,
    }) => _repository(http).createDca(
      amount: 25.5,
      currency: FiatCurrency.cad,
      frequency: frequency,
      network: network,
      address: 'lq1address',
    );

    test('sends the same request as the old client', () async {
      final http = FakeBbxHttp(
        body: {
          'result': {'element': dca},
        },
      );

      await create(http);

      final request = http.requests.single;
      expect(request.path, '/ak/api-ordertrigger');
      expect(
        jsonEncode(request.data),
        '{"jsonrpc":"2.0","id":"1","method":"createDCA","params":{"element":'
        '{"amountStr":"25.5","currencyCode":"CAD","recurringFrequency":'
        '"WEEKLY","recipientType":"OUT_LIQUID_ADDRESS",'
        '"address":"lq1address"}}}',
      );
    });

    test('sends every frequency and network as before', () async {
      for (final (frequency, wire) in [
        (DcaBuyFrequency.hourly, 'HOURLY'),
        (DcaBuyFrequency.daily, 'DAILY'),
        (DcaBuyFrequency.weekly, 'WEEKLY'),
        (DcaBuyFrequency.monthly, 'MONTHLY'),
      ]) {
        final http = FakeBbxHttp(
          body: {
            'result': {'element': dca},
          },
        );
        await create(http, frequency: frequency);
        final element = _params(http)['element'];
        if (element is! Map<String, Object?>) {
          fail('Expected a DCA request element');
        }
        expect(element['recurringFrequency'], wire);
      }
      for (final (network, wire) in [
        (BtcNetwork.bitcoin, 'OUT_BITCOIN_ADDRESS'),
        (BtcNetwork.lightning, 'OUT_LIGHTNING_ADDRESS'),
        (BtcNetwork.liquid, 'OUT_LIQUID_ADDRESS'),
      ]) {
        final http = FakeBbxHttp(
          body: {
            'result': {'element': dca},
          },
        );
        await create(http, network: network);
        final element = _params(http)['element'];
        if (element is! Map<String, Object?>) {
          fail('Expected a DCA request element');
        }
        expect(element['recipientType'], wire);
      }
    });

    test('maps the created DCA', () async {
      final created = _written(
        await create(
          FakeBbxHttp(
            body: {
              'result': {'element': dca},
            },
          ),
        ),
      );

      expect(created.amount, 25.5);
      expect(created.currency, FiatCurrency.cad);
      expect(created.frequency, DcaBuyFrequency.weekly);
      expect(created.network, BtcNetwork.liquid);
      expect(created.address, 'lq1address');
      expect(created.nextPurchaseDate, DateTime.utc(2026, 11, 27));
    });

    test('a created DCA with an unknown frequency is an unknown outcome, not a '
        'failure (DCA-2)', () async {
      expect(
        await create(
          FakeBbxHttp(
            body: {
              'result': {
                'element': {...dca, 'recurringFrequency': 'YEARLY'},
              },
            },
          ),
        ),
        isA<WriteOutcomeUnknown<Dca>>().having(
          (w) => w.reason,
          'reason',
          isNot(contains('YEARLY')),
        ),
      );
    });

    test('a timeout after sending is an unknown outcome', () async {
      expect(
        await create(FakeBbxHttp(error: DioExceptionType.receiveTimeout)),
        isA<WriteOutcomeUnknown<Dca>>(),
      );
    });

    test('a refusal keeps only its codes', () async {
      expect(
        await create(FakeBbxHttp(body: _rpcError)),
        isA<WriteRefused<Dca>>().having(
          (w) => w.reason.toString(),
          'diagnostics',
          isNot(contains('sat@example.com')),
        ),
      );
    });

    test('no stored key was not sent', () async {
      expect(
        await _signedOut(FakeBbxHttp()).createDca(
          amount: 1,
          currency: FiatCurrency.cad,
          frequency: DcaBuyFrequency.daily,
          network: BtcNetwork.bitcoin,
          address: 'bc1',
        ),
        isA<WriteNotSent<Dca>>().having(
          (w) => w.reason,
          'reason',
          ExchangeNotSentReason.signedOut,
        ),
      );
    });

    test('an unreadable key was not sent', () async {
      expect(
        await _unreadableKey(FakeBbxHttp()).createDca(
          amount: 1,
          currency: FiatCurrency.cad,
          frequency: DcaBuyFrequency.daily,
          network: BtcNetwork.bitcoin,
          address: 'bc1',
        ),
        isA<WriteNotSent<Dca>>().having(
          (w) => w.reason,
          'reason',
          ExchangeNotSentReason.credentialUnavailable,
        ),
      );
    });
  });
}

T _written<T>(ExchangeWrite<T> write) => switch (write) {
  WriteDone(:final value) => value,
  _ => fail('Unexpected write result: $write'),
};
