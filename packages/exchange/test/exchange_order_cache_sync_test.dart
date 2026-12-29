import 'dart:convert';
import 'dart:typed_data';

import 'package:bbx_api/bbx_api.dart' as bbx;
import 'package:dio/dio.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/src/data/bbx_api_order_repository.dart';
import 'package:exchange/src/data/exchange_order_cache_coordinator.dart';
import 'package:exchange/src/data/storage/exchange_order_cache_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'bbx_api_test_http.dart';
import 'in_memory_exchange_cache.dart';
import 'order_json_fixture.dart';

final class _OrderHttp extends FakeBbxHttp {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _OrderHttp(this.handler);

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

Map<String, Object?> _orderAt({
  required String id,
  required int orderNumber,
  required String createdAt,
  String orderStatus = 'Completed',
  String payinStatus = 'Completed',
  String payoutStatus = 'Completed',
  String confirmationDeadline = '2026-07-01T12:10:00.000Z',
}) => orderJsonFixture(
  orderId: id,
  orderStatus: orderStatus,
  payinStatus: payinStatus,
  payoutStatus: payoutStatus,
  overrides: {
    'orderNumber': orderNumber,
    'createdAt': createdAt,
    'confirmationDeadline': confirmationDeadline,
  },
);

Future<InMemoryExchangeCache> _openCache({
  String apiKey = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
}) => openInMemoryExchangeCache(mainnetApiKey: apiKey);

BbxApiOrderRepository _repo({
  required _OrderHttp http,
  required ExchangeOrderCacheStorage storage,
  required ExchangeOrderCacheCoordinator coordinator,
  required CacheSessionKey session,
}) {
  final client = http.client();
  Future<Result<T, ExchangeFailure>> run<T>(
    Future<Result<T, ExchangeFailure>> Function(bbx.Bbx) op, {
    CacheSessionKey? expectedSession,
  }) => op(client);
  return BbxApiOrderRepository(
    read: run,
    write: run,
    isTestnet: false,
    cacheStorage: storage,
    coordinator: coordinator,
    readSession: () async => Ok(session),
  );
}

void main() {
  group('BbxApiOrderRepository cache & incremental sync', () {
    test('Mode 1 backfill interrupted mid-run keeps complete=0; retry completes backfill and subsequent sync stops at cached overlap', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);

      var failPage2 = true;
      var listCalls = <int>[];
      final pages = <int, List<Map<String, Object?>>>{
        1: [
          _orderAt(
            id: 'o-3',
            orderNumber: 3,
            createdAt: '2026-07-03T12:00:00.000Z',
          ),
          _orderAt(
            id: 'o-2',
            orderNumber: 2,
            createdAt: '2026-07-02T12:00:00.000Z',
          ),
        ],
        2: [
          _orderAt(
            id: 'o-1',
            orderNumber: 1,
            createdAt: '2026-07-01T12:00:00.000Z',
          ),
        ],
        3: [
          _orderAt(
            id: 'o-0',
            orderNumber: 0,
            createdAt: '2026-06-30T12:00:00.000Z',
          ),
        ],
        4: const [],
      };

      final http = _OrderHttp((options) async {
        final data = options.data as Map<String, Object?>;
        final method = data['method'] as String;
        if (method == 'listOrderSummaries') {
          final params = data['params'] as Map<String, Object?>;
          final paginator = params['paginator'] as Map<String, Object?>;
          final page = paginator['page'] as int;
          listCalls.add(page);
          if (page == 2 && failPage2) {
            return _jsonResponse({'error': 'server error'}, status: 500);
          }
          return _jsonResponse({
            'result': {'elements': pages[page] ?? const []},
          });
        }
        fail('unexpected method: $method');
      });

      final repo = _repo(
        http: http,
        storage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session!,
      );

      // First attempt fails on page 2 -> error, complete stays 0.
      final first = await repo.getOrders();
      expect(first, isA<Err<List<Order>, ExchangeFailure>>());
      final owner = await ctx.storage.readAuthoritativeOwner(
        ExchangeEnvironment.mainnet,
      );
      final syncStateAfterFail = await ctx.storage.readSyncState(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner!,
      );
      expect(syncStateAfterFail?.backfillComplete ?? false, isFalse);

      // Retry succeeds -> full backfill completes (complete = 1).
      failPage2 = false;
      listCalls.clear();
      final second = await repo.getOrders();
      expect(second, isA<Ok<List<Order>, ExchangeFailure>>());
      final orders2 = (second as Ok<List<Order>, ExchangeFailure>).value;
      expect(orders2.map((o) => o.orderId).toList(), [
        'o-3',
        'o-2',
        'o-1',
        'o-0',
      ]);

      final syncStateAfterOk = await ctx.storage.readSyncState(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
      );
      expect(syncStateAfterOk?.backfillComplete, isTrue);

      // Add one new order on page 1; incremental sync stops once it hits
      // a full page of already-cached orders (page 2), never fetching page 3!
      pages[1] = [
        _orderAt(
          id: 'o-4',
          orderNumber: 4,
          createdAt: '2026-07-04T12:00:00.000Z',
        ),
        _orderAt(
          id: 'o-3',
          orderNumber: 3,
          createdAt: '2026-07-03T12:00:00.000Z',
        ),
      ];
      listCalls.clear();
      final third = await repo.getOrders();
      expect(third, isA<Ok<List<Order>, ExchangeFailure>>());
      final orders3 = (third as Ok<List<Order>, ExchangeFailure>).value;
      expect(orders3.map((o) => o.orderId).toList(), [
        'o-4',
        'o-3',
        'o-2',
        'o-1',
        'o-0',
      ]);
      expect(listCalls, [1, 2]);

      // Instant cached read returns all 5 orders without network.
      final cached = await repo.getCachedOrders();
      expect(cached, isA<Ok<CachedExchangeOrders, ExchangeFailure>>());
      final cachedValue =
          (cached as Ok<CachedExchangeOrders, ExchangeFailure>).value;
      expect(cachedValue.isWarm, isTrue);
      expect(cachedValue.orders.map((o) => o.orderId).toList(), [
        'o-4',
        'o-3',
        'o-2',
        'o-1',
        'o-0',
      ]);
    });

    test('Phase B skips BbxRpcFailure and sets reconcile_required=1, while propagating 5xx network failure', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);

      var phaseBMode = 'rpc_error';
      final refreshedIds = <String>[];

      final http = _OrderHttp((options) async {
        final data = options.data as Map<String, Object?>;
        final method = data['method'] as String;
        if (method == 'listOrderSummaries') {
          final page =
              ((data['params'] as Map)['paginator'] as Map)['page'] as int;
          if (page == 1) {
            return _jsonResponse({
              'result': {
                'elements': [
                  _orderAt(
                    id: 'head-completed',
                    orderNumber: 3,
                    createdAt: '2026-07-03T12:00:00.000Z',
                  ),
                ],
              },
            });
          }
          if (page == 2) {
            return _jsonResponse({
              'result': {
                'elements': [
                  _orderAt(
                    id: 'open-rpc',
                    orderNumber: 2,
                    createdAt: '2026-07-02T12:00:00.000Z',
                    orderStatus: 'In progress',
                    payinStatus: 'In progress',
                    payoutStatus: 'Not started',
                  ),
                  _orderAt(
                    id: 'open-ok',
                    orderNumber: 1,
                    createdAt: '2026-07-01T12:00:00.000Z',
                    orderStatus: 'In progress',
                    payinStatus: 'In progress',
                    payoutStatus: 'Not started',
                  ),
                ],
              },
            });
          }
          return _jsonResponse({
            'result': {'elements': const []},
          });
        }
        if (method == 'getOrderSummary') {
          final id = (data['params'] as Map)['orderId'] as String;
          refreshedIds.add(id);
          if (id == 'open-rpc') {
            if (phaseBMode == 'rpc_error') {
              return _jsonResponse({
                'error': {'code': -32000, 'message': 'Order not found'},
              });
            }
            return _jsonResponse({'error': 'upstream down'}, status: 503);
          }
          return _jsonResponse({
            'result': {
              'element': _orderAt(
                id: 'open-ok',
                orderNumber: 1,
                createdAt: '2026-07-01T12:00:00.000Z',
                orderStatus: 'Completed',
                payinStatus: 'Completed',
                payoutStatus: 'Completed',
              ),
            },
          });
        }
        fail('unexpected method: $method');
      });

      final repo = _repo(
        http: http,
        storage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session!,
      );

      // Cold backfill completes with two open orders.
      expect(await repo.getOrders(), isA<Ok<List<Order>, ExchangeFailure>>());

      // Incremental sync runs Phase B:
      // open-rpc returns BbxRpcFailure -> skipped + reconcile_required = 1,
      // open-ok transitions to Completed.
      refreshedIds.clear();
      final inc1 = await repo.getOrders();
      expect(inc1, isA<Ok<List<Order>, ExchangeFailure>>());
      expect(refreshedIds, containsAll(['open-rpc', 'open-ok']));

      final owner = await ctx.storage.readAuthoritativeOwner(
        ExchangeEnvironment.mainnet,
      );
      final syncState = await ctx.storage.readSyncState(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner!,
      );
      expect(syncState?.reconcileRequired, isTrue);

      // Reset reconcile_required and had_rejected_rows to 0 so we test
      // Phase B 5xx propagation directly on Mode 1.
      await ctx.db.customStatement(
        'UPDATE exchange_order_sync_state '
        'SET reconcile_required = 0, had_rejected_rows = 0 '
        "WHERE environment = 'mainnet'",
      );
      phaseBMode = 'http_503';
      final inc2 = await repo.getOrders();
      expect(inc2, isA<Err<List<Order>, ExchangeFailure>>());
    });

    test(
      'Mode 2 full sweep purges ghost open orders when reconcile_required=1',
      () async {
        final ctx = await _openCache();
        addTearDown(ctx.dispose);

        var includeGhost = true;
        final http = _OrderHttp((options) async {
          final data = options.data as Map<String, Object?>;
          final method = data['method'] as String;
          if (method == 'listOrderSummaries') {
            final page =
                ((data['params'] as Map)['paginator'] as Map)['page'] as int;
            if (page == 1) {
              return _jsonResponse({
                'result': {
                  'elements': [
                    if (includeGhost)
                      _orderAt(
                        id: 'ghost-open',
                        orderNumber: 2,
                        createdAt: '2026-07-02T12:00:00.000Z',
                        orderStatus: 'In progress',
                        payinStatus: 'In progress',
                        payoutStatus: 'Not started',
                      ),
                    _orderAt(
                      id: 'o-1',
                      orderNumber: 1,
                      createdAt: '2026-07-01T12:00:00.000Z',
                    ),
                  ],
                },
              });
            }
            return _jsonResponse({
              'result': {'elements': const []},
            });
          }
          fail('unexpected method: $method');
        });

        final repo = _repo(
          http: http,
          storage: ctx.storage,
          coordinator: ctx.coordinator,
          session: ctx.session!,
        );

        expect(await repo.getOrders(), isA<Ok<List<Order>, ExchangeFailure>>());

        // Mark reconcile_required = 1 and drop ghost-open from server.
        includeGhost = false;
        await ctx.db.customStatement(
          'UPDATE exchange_order_sync_state SET reconcile_required = 1 '
          "WHERE environment = 'mainnet'",
        );

        final reconciled = await repo.getOrders();
        expect(reconciled, isA<Ok<List<Order>, ExchangeFailure>>());
        final list = (reconciled as Ok<List<Order>, ExchangeFailure>).value;
        expect(list.map((o) => o.orderId).toList(), ['o-1']);

        final owner = await ctx.storage.readAuthoritativeOwner(
          ExchangeEnvironment.mainnet,
        );
        final state = await ctx.storage.readSyncState(
          environment: ExchangeEnvironment.mainnet,
          expectedOwner: owner!,
        );
        expect(state?.reconcileRequired, isFalse);
      },
    );

    test('degraded SQLite falls back to full paginated network fetch without truncation', () async {
      final ctx = await _openCache();
      // Close DB immediately to force SQLite failure on every cache access.
      await ctx.dispose();

      final http = _OrderHttp((options) async {
        final data = options.data as Map<String, Object?>;
        final page =
            ((data['params'] as Map)['paginator'] as Map)['page'] as int;
        if (page == 1) {
          return _jsonResponse({
            'result': {
              'elements': [
                _orderAt(
                  id: 'o-2',
                  orderNumber: 2,
                  createdAt: '2026-07-02T12:00:00.000Z',
                ),
              ],
            },
          });
        }
        if (page == 2) {
          return _jsonResponse({
            'result': {
              'elements': [
                _orderAt(
                  id: 'o-1',
                  orderNumber: 1,
                  createdAt: '2026-07-01T12:00:00.000Z',
                ),
              ],
            },
          });
        }
        return _jsonResponse({
          'result': {'elements': const []},
        });
      });

      final repo = _repo(
        http: http,
        storage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session!,
      );

      final result = await repo.getOrders();
      expect(result, isA<Ok<List<Order>, ExchangeFailure>>());
      final list = (result as Ok<List<Order>, ExchangeFailure>).value;
      expect(list.map((o) => o.orderId).toList(), ['o-2', 'o-1']);
    });

    test('getOrder rejects stale server regression contradicting terminal guard and lifts expired guard on newer deadline', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);

      final owner = (await ctx.storage.readAuthoritativeOwner(
        ExchangeEnvironment.mainnet,
      ))!;

      // Persist a terminal guard for o-term and a renewable expired guard for o-exp.
      await ctx.storage.upsertGuard(
        environment: ExchangeEnvironment.mainnet,
        scope: ExchangeOrderCacheStorage.ordersScope,
        expectedOwner: owner,
        guard: (
          itemId: 'o-term',
          kind: OrderGuardKind.terminal,
          statusValue: OrderStatus.completed.value,
          referenceDeadlineMs: null,
        ),
      );
      await ctx.storage.upsertGuard(
        environment: ExchangeEnvironment.mainnet,
        scope: ExchangeOrderCacheStorage.ordersScope,
        expectedOwner: owner,
        guard: (
          itemId: 'o-exp',
          kind: OrderGuardKind.terminal,
          statusValue: OrderStatus.expired.value,
          referenceDeadlineMs: DateTime.parse('2026-07-01T12:10:00.000Z')
              .millisecondsSinceEpoch,
        ),
      );

      final http = _OrderHttp((options) async {
        final data = options.data as Map<String, Object?>;
        final id = (data['params'] as Map)['orderId'] as String;
        if (id == 'o-term') {
          // Stale server says In Progress for a completed order -> contradiction!
          return _jsonResponse({
            'result': {
              'element': _orderAt(
                id: 'o-term',
                orderNumber: 10,
                createdAt: '2026-07-01T12:00:00.000Z',
                orderStatus: 'In progress',
                payinStatus: 'In progress',
                payoutStatus: 'Not started',
              ),
            },
          });
        }
        // o-exp renewed with a strictly later confirmationDeadline!
        return _jsonResponse({
          'result': {
            'element': _orderAt(
              id: 'o-exp',
              orderNumber: 11,
              createdAt: '2026-07-01T12:00:00.000Z',
              orderStatus: 'In progress',
              payinStatus: 'In progress',
              payoutStatus: 'Not started',
              confirmationDeadline: '2026-07-01T12:30:00.000Z',
            ),
          },
        });
      });

      final repo = _repo(
        http: http,
        storage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session!,
      );

      final termResult = await repo.getOrder('o-term');
      expect(termResult, isA<Err<Order, ExchangeFailure>>());

      final expResult = await repo.getOrder('o-exp');
      expect(expResult, isA<Ok<Order, ExchangeFailure>>());
      final guardsAfter = await ctx.storage.readGuards(
        environment: ExchangeEnvironment.mainnet,
        scope: ExchangeOrderCacheStorage.ordersScope,
        expectedOwner: owner,
      );
      expect(guardsAfter?.containsKey('o-exp'), isFalse);
    });
  });
}
