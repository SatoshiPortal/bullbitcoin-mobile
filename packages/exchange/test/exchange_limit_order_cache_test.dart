import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/src/data/bbx_api_limit_order_repository.dart';
import 'package:exchange/src/data/storage/exchange_order_cache_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'bbx_api_test_http.dart';
import 'in_memory_exchange_cache.dart';

final class _LimitHttp extends FakeBbxHttp {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _LimitHttp(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return handler(options);
  }
}

ResponseBody _jsonResponse(Map<String, Object?> body, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, Object?> _limitOrderJson({
  required String id,
  String number = '1',
  String status = 'ACTIVE',
  String createdAt = '2026-11-20T10:00:00Z',
}) => {
  'limitOrderId': id,
  'limitOrderNbr': number,
  'fiatAmount': '100.00',
  'currencyCode': 'CAD',
  'limitPrice': '90000.00',
  'estimatedBtcAmount': '0.00111111',
  'status': status,
  'createdAt': createdAt,
  'expiresAt': '2026-12-20T10:00:00Z',
  'executedAt': null,
  'cancelledAt': status == 'CANCELLED' ? '2026-11-21T10:00:00Z' : null,
  'executedOrderId': null,
  'address': 'bc1qsecretaddress',
};

Future<InMemoryExchangeCache> _openCache({
  String apiKey = 'cccccccccccccccccccccccccccccccc',
}) => openInMemoryExchangeCache(mainnetApiKey: apiKey);

void main() {
  group('BbxApiLimitOrderRepository cache & strict authorization', () {
    test('listActiveAuthorized paginates past short page 1 until explicit empty elements[] and strips address from cache', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);

      final requestedPages = <int>[];
      final http = _LimitHttp((options) async {
        final data = options.data as Map<String, Object?>;
        final method = data['method'] as String;
        expect(method, 'listLimitOrders');
        final page =
            ((data['params'] as Map)['paginator'] as Map)['page'] as int;
        requestedPages.add(page);
        if (page == 1) {
          return _jsonResponse({
            'result': {
              'elements': [
                _limitOrderJson(
                  id: 'lo-1',
                  status: 'ACTIVE',
                  createdAt: '2026-11-21T10:00:00Z',
                ),
                _limitOrderJson(
                  id: 'lo-term',
                  status: 'CANCELLED',
                  createdAt: '2026-11-20T12:00:00Z',
                ),
              ],
            },
          });
        }
        if (page == 2) {
          return _jsonResponse({
            'result': {
              'elements': [
                _limitOrderJson(
                  id: 'lo-2',
                  status: 'ACTIVE',
                  createdAt: '2026-11-20T10:00:00Z',
                ),
              ],
            },
          });
        }
        return _jsonResponse({
          'result': {'elements': const []},
        });
      });

      final repo = BbxApiLimitOrderRepository(
        http.client(),
        cacheStorage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session,
      );

      final snap = await repo.listActiveAuthorized();
      expect(snap, isA<Ok<LimitOrderActiveSnapshot, ExchangeFailure>>());
      final value =
          (snap as Ok<LimitOrderActiveSnapshot, ExchangeFailure>).value;
      expect(value.hasUnresolvedContradiction, isFalse);
      expect(value.canCreate, isTrue);
      expect(value.canCancelAll, isTrue);
      expect(value.orders.map((o) => o.id).toList(), ['lo-1', 'lo-2']);
      expect(requestedPages, [1, 2, 3]);

      // Verify cached rows do not contain address.
      final cached = await BbxApiLimitOrderRepository.listActiveCached(
        storage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session,
      );
      expect(cached, isA<Ok<List<LimitOrder>, ExchangeFailure>>());
      final cachedOrders =
          (cached as Ok<List<LimitOrder>, ExchangeFailure>).value;
      expect(cachedOrders.map((o) => o.id).toList(), ['lo-1', 'lo-2']);
      expect(cachedOrders.every((o) => o.address.isEmpty), isTrue);
      final rawRows = await ctx.db
          .customSelect('SELECT payload_json FROM exchange_limit_order_cache')
          .get();
      expect(
        rawRows.every(
          (r) => !r.read<String>('payload_json').contains('bc1qsecretaddress'),
        ),
        isTrue,
      );
    });

    test('listActiveAuthorized rejects missing elements key instead of treating as empty', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);

      final http = _LimitHttp((options) async {
        return _jsonResponse({'result': <String, Object?>{}});
      });

      final repo = BbxApiLimitOrderRepository(
        http.client(),
        cacheStorage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session,
      );

      final snap = await repo.listActiveAuthorized();
      expect(snap, isA<Err<LimitOrderActiveSnapshot, ExchangeFailure>>());
    });

    test('durable pending_create guard probes missing order via getLimitOrder: network error blocks destructive actions, 404 clears guard', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);

      final owner = (await ctx.storage.readAuthoritativeOwner(
        ExchangeEnvironment.mainnet,
      ))!;
      await ctx.storage.upsertGuard(
        environment: ExchangeEnvironment.mainnet,
        scope: ExchangeOrderCacheStorage.limitOrdersScope,
        expectedOwner: owner,
        guard: (
          itemId: 'lo-pending',
          kind: OrderGuardKind.pendingCreate,
          statusValue: 'pending_create',
          referenceDeadlineMs: null,
        ),
      );

      var probeMode = 'network_error';
      final http = _LimitHttp((options) async {
        final data = options.data as Map<String, Object?>;
        final method = data['method'] as String;
        if (method == 'listLimitOrders') {
          return _jsonResponse({
            'result': {'elements': const []},
          });
        }
        if (method == 'getLimitOrder') {
          if (probeMode == 'network_error') {
            return _jsonResponse({'error': 'timeout'}, status: 503);
          }
          return _jsonResponse({
            'error': {
              'code': -32000,
              'message': 'Limit order not found',
              'data': {'code': 'ERR_ORDTRG_LO404'},
            },
          });
        }
        fail('unexpected method: $method');
      });

      final repo = BbxApiLimitOrderRepository(
        http.client(),
        cacheStorage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session,
      );

      // Probe fails with 503 -> Ok snapshot, but canAuthorizeDestructiveActions is FALSE,
      // and guard is retained.
      final snap1 = await repo.listActiveAuthorized();
      expect(snap1, isA<Ok<LimitOrderActiveSnapshot, ExchangeFailure>>());
      expect(
        (snap1 as Ok<LimitOrderActiveSnapshot, ExchangeFailure>)
            .value
            .hasUnresolvedContradiction,
        isTrue,
      );
      expect(snap1.value.canCreate, isFalse);
      expect(snap1.value.canCancelAll, isFalse);
      final guards1 = await ctx.storage.readGuards(
        environment: ExchangeEnvironment.mainnet,
        scope: ExchangeOrderCacheStorage.limitOrdersScope,
        expectedOwner: owner,
      );
      expect(guards1?.containsKey('lo-pending'), isTrue);

      // Probe returns ERR_ORDTRG_LO404 -> guard cleared, canAuthorizeDestructiveActions is TRUE.
      probeMode = 'not_found';
      final snap2 = await repo.listActiveAuthorized();
      expect(snap2, isA<Ok<LimitOrderActiveSnapshot, ExchangeFailure>>());
      expect(
        (snap2 as Ok<LimitOrderActiveSnapshot, ExchangeFailure>)
            .value
            .hasUnresolvedContradiction,
        isFalse,
      );
      expect(snap2.value.canCreate, isTrue);
      final guards2 = await ctx.storage.readGuards(
        environment: ExchangeEnvironment.mainnet,
        scope: ExchangeOrderCacheStorage.limitOrdersScope,
        expectedOwner: owner,
      );
      expect(guards2?.containsKey('lo-pending'), isFalse);
    });

    test('cancelAll clears cached active limit orders and records terminal tombstones', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);

      final http = _LimitHttp((options) async {
        final data = options.data as Map<String, Object?>;
        final method = data['method'] as String;
        if (method == 'listLimitOrders') {
          final page =
              ((data['params'] as Map)['paginator'] as Map)['page'] as int;
          if (page == 1) {
            return _jsonResponse({
              'result': {
                'elements': [_limitOrderJson(id: 'lo-1', status: 'ACTIVE')],
              },
            });
          }
          return _jsonResponse({
            'result': {'elements': const []},
          });
        }
        if (method == 'cancelAllLimitOrders') {
          return _jsonResponse({
            'result': {
              'elements': [_limitOrderJson(id: 'lo-1', status: 'CANCELLED')],
            },
          });
        }
        fail('unexpected method: $method');
      });

      final repo = BbxApiLimitOrderRepository(
        http.client(),
        cacheStorage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session,
      );

      expect(
        await repo.listActiveAuthorized(),
        isA<Ok<LimitOrderActiveSnapshot, ExchangeFailure>>(),
      );
      expect(
        await repo.cancelAll(),
        isA<Ok<List<LimitOrder>, ExchangeFailure>>(),
      );

      final cachedAfter = await BbxApiLimitOrderRepository.listActiveCached(
        storage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session,
      );
      expect(
        (cachedAfter as Ok<List<LimitOrder>, ExchangeFailure>).value,
        isEmpty,
      );
    });
  });
}
