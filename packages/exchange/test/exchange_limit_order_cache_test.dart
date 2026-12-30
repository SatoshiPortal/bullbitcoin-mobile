import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/src/data/bbx_api_limit_order_repository.dart';
import 'package:exchange/src/data/exchange_order_cache_coordinator.dart';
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
    test('recovered create durably reserves capacity when missing from the active scan', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);
      var recovering = true;
      final http = _LimitHttp((options) async {
        final data = options.data as Map<String, Object?>;
        final params = data['params'] as Map?;
        final paginator = params?['paginator'] as Map?;
        final elements = switch (paginator?['page']) {
          1 when recovering => [_limitOrderJson(id: 'recovered')],
          1 => [
            for (var i = 1; i <= 4; i++)
              _limitOrderJson(id: 'existing-$i', number: '$i'),
          ],
          _ => <Map<String, Object?>>[],
        };
        return _jsonResponse({
          'result': {'elements': elements},
        });
      });
      final repo = BbxApiLimitOrderRepository(
        http.client(),
        cacheStorage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session,
      );
      final recovered = await repo.findCreatedLimitOrder(
        LimitOrderDraft(
          limitPrice: 90000,
          fiatAmount: 100,
          currency: FiatCurrency.cad,
          address: 'bc1qsecretaddress',
        ),
      );
      expect(
        recovered,
        isA<Ok<LimitOrder?, ExchangeFailure>>().having(
          (result) => result.value?.id,
          'recovered order',
          'recovered',
        ),
      );

      // Use a new coordinator so an in-memory guard alone cannot pass.
      recovering = false;
      final reopened = BbxApiLimitOrderRepository(
        http.client(),
        cacheStorage: ctx.storage,
        coordinator: ExchangeOrderCacheCoordinator(),
        session: ctx.session,
      );
      final snapshot = await reopened.listActiveAuthorized();
      expect(
        snapshot,
        isA<Ok<LimitOrderActiveSnapshot, ExchangeFailure>>()
            .having((result) => result.value.effectiveOpenCount, 'count', 5)
            .having((result) => result.value.canCreate, 'can create', isFalse),
      );
    });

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

    test('listActive reads only page one with overlays and guards and leaves the full snapshot and its floor alone', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);
      final pages = <int>[];
      var recovering = false;
      final http = _LimitHttp((options) async {
        final data = options.data as Map<String, Object?>;
        expect(data['method'], 'listLimitOrders');
        final paginator = (data['params'] as Map)['paginator'] as Map;
        final page = paginator['page'] as int;
        if (!recovering) expect(paginator['pageSize'], 50);
        pages.add(page);
        return _jsonResponse({
          'result': {
            'elements': switch (page) {
              1 when recovering => [_limitOrderJson(id: 'overlay')],
              1 => [
                _limitOrderJson(id: 'page-one'),
                _limitOrderJson(id: 'terminal'),
              ],
              2 => [_limitOrderJson(id: 'page-two')],
              _ => [],
            },
          },
        });
      });
      final repo = BbxApiLimitOrderRepository(
        http.client(),
        cacheStorage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session,
      );
      final session = ctx.session!;
      const scopeName = ExchangeOrderCacheStorage.limitOrdersScope;
      final owner = (await ctx.storage.readAuthoritativeOwner(
        session.environment,
      ))!;
      await ctx.storage.upsertGuard(
        environment: session.environment,
        expectedOwner: owner,
        scope: scopeName,
        guard: (
          itemId: 'terminal',
          kind: OrderGuardKind.terminal,
          statusValue: LimitOrderStatus.cancelled.value,
          referenceDeadlineMs: null,
        ),
      );
      final full =
          await repo.listActiveAuthorized()
              as Ok<LimitOrderActiveSnapshot, ExchangeFailure>;
      expect(pages, [1, 2, 3]);
      expect(
        full.value.orders.map((o) => o.id),
        unorderedEquals(['page-one', 'page-two']),
      );
      expect(full.value.hasUnresolvedContradiction, isTrue);

      recovering = true;
      expect(
        await repo.findCreatedLimitOrder(
          LimitOrderDraft(
            limitPrice: 90000,
            fiatAmount: 100,
            currency: FiatCurrency.cad,
            address: 'bc1qsecretaddress',
          ),
        ),
        isA<Ok<LimitOrder?, ExchangeFailure>>().having(
          (result) => result.value?.id,
          'recovered order',
          'overlay',
        ),
      );
      recovering = false;

      pages.clear();
      final passive =
          await repo.listActive() as Ok<List<LimitOrder>, ExchangeFailure>;
      expect(pages, [1]);
      expect(
        passive.value.map((o) => o.id),
        unorderedEquals(['page-one', 'overlay']),
      );
      final stored = await ctx.storage.readCachedActiveLimitOrders(
        environment: session.environment,
        expectedOwner: owner,
      );
      expect(
        stored?.rows.map((r) => r.limitOrderId),
        unorderedEquals(['page-one', 'page-two']),
      );

      final scope = (
        environment: session.environment,
        epoch: session.epoch,
        fingerprint: session.fingerprint,
        scope: scopeName,
      );
      ctx.coordinator.bumpScopeFloor(scope);
      pages.clear();
      expect(
        await repo.listActive(),
        isA<Ok<List<LimitOrder>, ExchangeFailure>>(),
      );
      expect(pages, [1]);
      expect(ctx.coordinator.isLimitSnapshotInvalidated(scope), isTrue);
    });

    test('limit details correct a durable terminal guard without dropping it on a failed upsert', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);
      final owner = (await ctx.storage.readAuthoritativeOwner(
        ExchangeEnvironment.mainnet,
      ))!;
      const scope = ExchangeOrderCacheStorage.limitOrdersScope;
      await ctx.storage.upsertGuard(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: scope,
        guard: (
          itemId: 'reopened',
          kind: OrderGuardKind.terminal,
          statusValue: LimitOrderStatus.cancelled.value,
          referenceDeadlineMs: null,
        ),
      );
      final wire = _limitOrderJson(id: 'reopened');
      final http = _LimitHttp((options) async {
        final data = options.data as Map<String, Object?>;
        return _jsonResponse({
          'result': data['method'] == 'getLimitOrder'
              ? wire
              : {
                  'elements': [wire],
                },
        });
      });
      final repo = BbxApiLimitOrderRepository(
        http.client(),
        cacheStorage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session,
      );

      await ctx.db.customStatement(
        'CREATE TRIGGER refuse_live_limit_order '
        'BEFORE INSERT ON exchange_limit_order_cache BEGIN '
        "SELECT RAISE(ABORT, 'test write failure'); END",
      );
      expect(
        await repo.get('reopened'),
        isA<Ok<LimitOrder, ExchangeFailure>>(),
      );
      final blocked = await ctx.storage.readCachedActiveLimitOrders(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
      );
      expect(blocked?.guards, contains('reopened'));
      expect(blocked?.rows, isEmpty);
      await ctx.db.customStatement('DROP TRIGGER refuse_live_limit_order');

      final detail =
          await repo.get('reopened') as Ok<LimitOrder, ExchangeFailure>;
      expect(detail.value.address, wire['address']);
      final repaired = await ctx.storage.readCachedActiveLimitOrders(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
      );
      expect(repaired?.guards, isEmpty);
      expect(repaired?.rows.single.limitOrderId, 'reopened');
      final passive =
          await repo.listActive() as Ok<List<LimitOrder>, ExchangeFailure>;
      expect(passive.value.single.id, 'reopened');
    });

    for (final cancelAll in [false, true]) {
      test(
        'limit detail in flight before ${cancelAll ? 'cancel all' : 'cancel'} is stale and leaves the terminal guard',
        () async {
          final ctx = await _openCache();
          addTearDown(ctx.dispose);
          final arrived = Completer<void>();
          final release = Completer<void>();
          final owner = (await ctx.storage.readAuthoritativeOwner(
            ExchangeEnvironment.mainnet,
          ))!;
          const scope = ExchangeOrderCacheStorage.limitOrdersScope;
          if (cancelAll) {
            // The order is absent from the cancel-all response: only the scope
            // floor can block the earlier detail call from clearing this guard.
            await ctx.storage.upsertGuard(
              environment: ExchangeEnvironment.mainnet,
              expectedOwner: owner,
              scope: scope,
              guard: (
                itemId: 'order',
                kind: OrderGuardKind.terminal,
                statusValue: LimitOrderStatus.cancelled.value,
                referenceDeadlineMs: null,
              ),
            );
          }
          final http = _LimitHttp((options) async {
            final data = options.data as Map<String, Object?>;
            switch (data['method']) {
              case 'getLimitOrder':
                if (!arrived.isCompleted) arrived.complete();
                await release.future;
                return _jsonResponse({'result': _limitOrderJson(id: 'order')});
              case 'cancelLimitOrder':
                return _jsonResponse({
                  'result': _limitOrderJson(id: 'order', status: 'CANCELLED'),
                });
              case 'cancelAllLimitOrders':
                return _jsonResponse({
                  'result': {'elements': []},
                });
              default:
                fail('unexpected method: ${data['method']}');
            }
          });
          final repo = BbxApiLimitOrderRepository(
            http.client(),
            cacheStorage: ctx.storage,
            coordinator: ctx.coordinator,
            session: ctx.session,
          );
          final pending = repo.get('order');
          await arrived.future;
          try {
            if (cancelAll) {
              expect(
                await repo.cancelAll(),
                isA<Ok<List<LimitOrder>, ExchangeFailure>>(),
              );
            } else {
              expect(
                await repo.cancel('order'),
                isA<Ok<LimitOrder, ExchangeFailure>>(),
              );
            }
          } finally {
            release.complete();
          }
          final stale = isA<Err<LimitOrder, ExchangeFailure>>().having(
            (r) => r.failure,
            'failure',
            isA<ExchangeOperationStaleFailure>(),
          );
          expect(await pending, stale);
          if (!cancelAll) expect(await repo.get('order'), stale);
          final guards = await ctx.storage.readGuards(
            environment: ExchangeEnvironment.mainnet,
            expectedOwner: owner,
            scope: scope,
          );
          expect(
            guards?['order']?.statusValue,
            LimitOrderStatus.cancelled.value,
          );
        },
      );
    }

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
