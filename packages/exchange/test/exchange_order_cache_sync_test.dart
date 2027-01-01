import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bbx_api/bbx_api.dart' as bbx;
import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/src/data/bbx_api_order_repository.dart';
import 'package:exchange/src/data/exchange_order_cache_coordinator.dart';
import 'package:exchange/src/data/order_cache_codec.dart';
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
  Future<Result<CacheSessionKey?, ExchangeFailure>> Function()? readSession,
}) {
  final client = http.client();
  Future<Result<T, ExchangeFailure>> run<T>(
    Future<Result<T, ExchangeFailure>> Function(bbx.Bbx) op, {
    CacheSessionKey? expectedSession,
  }) => op(client);
  return BbxApiOrderRepository(
    read: run,
    write: run,
    environment: ExchangeEnvironment.mainnet,
    cacheStorage: storage,
    coordinator: coordinator,
    readSession: readSession ?? () async => Ok(session),
  );
}

int _requestedPage(RequestOptions options) {
  final data = options.data as Map<String, Object?>;
  final params = data['params'] as Map<String, Object?>;
  final paginator = params['paginator'] as Map<String, Object?>;
  return paginator['page'] as int;
}

ResponseBody _page(List<Map<String, Object?>> rows) => _jsonResponse({
  'result': {'elements': rows},
});

Map<String, Object?> _numberedOrder(int page) => _orderAt(
  id: 'o-$page',
  orderNumber: page,
  createdAt: '2026-07-01T12:00:00.000Z',
);

typedef _ProgressResult = Result<ExchangeOrdersSnapshot, ExchangeFailure>;

ExchangeOrdersSnapshot _snapshot(_ProgressResult result) => switch (result) {
  Ok(:final value) => value,
  Err(:final failure) => fail('Expected order progress, got $failure'),
};

void main() {
  group('Warm order progress', () {
    for (final status in [500, 401]) {
      test(
        'previews before network I/O and settles after HTTP $status',
        () async {
          final ctx = await _openCache();
          addTearDown(ctx.dispose);
          var offline = false;
          final http = _OrderHttp((options) async {
            if (offline) return _jsonResponse({}, status: status);
            return _page([if (_requestedPage(options) == 1) _numberedOrder(1)]);
          });
          final repo = _repo(
            http: http,
            storage: ctx.storage,
            coordinator: ctx.coordinator,
            session: ctx.session!,
          );
          expect(
            await repo.getOrders(),
            isA<Ok<List<Order>, ExchangeFailure>>(),
          );
          offline = true;
          final previousRequests = http.requests.length;
          final snapshots = await repo.watchOrders().map((result) {
            if (result case Ok(value: final snapshot)
                when snapshot.freshness == ExchangeOrdersFreshness.cached) {
              expect(http.requests, hasLength(previousRequests));
            }
            return result;
          }).toList();

          expect(snapshots, hasLength(2));
          final cached = _snapshot(snapshots.first);
          expect(cached.freshness, ExchangeOrdersFreshness.cached);
          expect(cached.isTerminal, isFalse);
          expect(cached.failure, isNull);
          if (status == 500) {
            final stale = _snapshot(snapshots.last);
            expect(stale.freshness, ExchangeOrdersFreshness.stale);
            expect(stale.isTerminal, isTrue);
            expect(stale.failure, isA<ExchangeOrderLoadFailure>());
            expect(stale.orders.map((order) => order.orderId), ['o-1']);
          } else {
            expect(
              snapshots.last,
              isA<Err<ExchangeOrdersSnapshot, ExchangeFailure>>(),
            );
          }
        },
      );
    }
  });

  group('Cold order progress', () {
    test(
      'publishes pages 1 and 5 before commit and replays to a late watcher',
      () async {
        final ctx = await _openCache();
        addTearDown(ctx.dispose);
        final page2 = Completer<void>();
        final page6 = Completer<void>();
        final enteredPage2 = Completer<void>();
        final enteredPage6 = Completer<void>();
        addTearDown(() {
          if (!page2.isCompleted) page2.complete();
          if (!page6.isCompleted) page6.complete();
        });
        final requested = <int>[];
        final repo = _repo(
          http: _OrderHttp((options) async {
            final page = _requestedPage(options);
            requested.add(page);
            if (page == 2) {
              if (!enteredPage2.isCompleted) enteredPage2.complete();
              await page2.future;
            }
            if (page == 6) {
              if (!enteredPage6.isCompleted) enteredPage6.complete();
              await page6.future;
            }
            return _page([if (page <= 5) _numberedOrder(page)]);
          }),
          storage: ctx.storage,
          coordinator: ctx.coordinator,
          session: ctx.session!,
        );
        final owner = (await ctx.storage.readAuthoritativeOwner(
          ExchangeEnvironment.mainnet,
        ))!;
        Future<bool> isComplete() async =>
            (await ctx.storage.readSyncState(
              environment: ExchangeEnvironment.mainnet,
              expectedOwner: owner,
            ))?.backfillComplete ??
            false;
        final first = StreamIterator(repo.watchOrders());
        addTearDown(first.cancel);
        expect(await first.moveNext(), isTrue);
        expect(
          _snapshot(first.current).freshness,
          ExchangeOrdersFreshness.partial,
        );
        expect(_snapshot(first.current).orders.map((o) => o.orderId), ['o-1']);
        expect(await isComplete(), isFalse);

        final late = StreamIterator(repo.watchOrders());
        addTearDown(late.cancel);
        expect(await late.moveNext(), isTrue);
        expect(_snapshot(late.current).orders.map((o) => o.orderId), ['o-1']);
        expect(
          _snapshot(late.current).freshness,
          ExchangeOrdersFreshness.partial,
        );
        await enteredPage2.future;
        expect(requested, [1, 2]);

        page2.complete();
        for (final watcher in [first, late]) {
          expect(await watcher.moveNext(), isTrue);
          expect(
            _snapshot(watcher.current).freshness,
            ExchangeOrdersFreshness.partial,
          );
          expect(_snapshot(watcher.current).orders, hasLength(5));
        }
        await enteredPage6.future;
        expect(requested, [1, 2, 3, 4, 5, 6]);
        expect(await isComplete(), isFalse);

        page6.complete();
        for (final watcher in [first, late]) {
          expect(await watcher.moveNext(), isTrue);
          expect(
            _snapshot(watcher.current).freshness,
            ExchangeOrdersFreshness.complete,
          );
          expect(_snapshot(watcher.current).orders, hasLength(5));
          expect(await watcher.moveNext(), isFalse);
        }
        expect(await isComplete(), isTrue);
      },
    );

    test(
      'partial excludes old and rejected rows and respects guards and overlays',
      () async {
        final ctx = await _openCache();
        addTearDown(ctx.dispose);
        var initial = true;
        final repo = _repo(
          http: _OrderHttp((options) async {
            if (_requestedPage(options) != 1) {
              return initial ? _jsonResponse({}, status: 500) : _page([]);
            }
            return _page([
              if (initial) ...[
                _numberedOrder(1),
                {..._numberedOrder(2), 'orderStatus': 'In progress'},
                _numberedOrder(3),
              ] else ...[
                {..._numberedOrder(2), 'orderStatus': 'In progress'},
                {'orderId': 'o-3'},
                {..._numberedOrder(4), 'orderStatus': 'In progress'},
                _numberedOrder(5),
              ],
            ]);
          }),
          storage: ctx.storage,
          coordinator: ctx.coordinator,
          session: ctx.session!,
        );
        final initialResults = await repo.watchOrders().toList();
        expect(
          initialResults.last,
          isA<Err<ExchangeOrdersSnapshot, ExchangeFailure>>(),
        );
        final partialOrders = _snapshot(initialResults.first).orders;
        final session = ctx.session!;
        for (final order in partialOrders.where((o) => o.orderId != 'o-3')) {
          ctx.coordinator.recordConfirmedMutation(
            key: (
              environment: session.environment,
              epoch: session.epoch,
              fingerprint: session.fingerprint,
              scope: ExchangeOrderCacheStorage.ordersScope,
              id: order.orderId,
            ),
            entity: order.copyWith(orderStatus: OrderStatus.completed),
            rank: orderStatusRank(OrderStatus.completed),
          );
        }
        final owner = (await ctx.storage.readAuthoritativeOwner(
          ExchangeEnvironment.mainnet,
        ))!;
        await ctx.storage.upsertGuard(
          environment: ExchangeEnvironment.mainnet,
          scope: ExchangeOrderCacheStorage.ordersScope,
          expectedOwner: owner,
          guard: (
            itemId: 'o-4',
            kind: OrderGuardKind.terminal,
            statusValue: OrderStatus.completed.value,
            referenceDeadlineMs: null,
          ),
        );
        initial = false;
        final results = await repo.watchOrders().toList();
        final partial = _snapshot(results.first);
        expect(partial.freshness, ExchangeOrdersFreshness.partial);
        expect(
          {
            for (final order in partial.orders)
              order.orderId: order.orderStatus,
          },
          {'o-2': OrderStatus.completed, 'o-5': OrderStatus.completed},
        );
        expect(
          _snapshot(results.last).freshness,
          ExchangeOrdersFreshness.complete,
        );
      },
    );

    test(
      'cancelling the watcher does not cancel its shared backfill',
      () async {
        final ctx = await _openCache();
        addTearDown(ctx.dispose);
        final release = Completer<void>();
        final repo = _repo(
          http: _OrderHttp((options) async {
            final page = _requestedPage(options);
            if (page == 2) await release.future;
            return _page([if (page <= 2) _numberedOrder(page)]);
          }),
          storage: ctx.storage,
          coordinator: ctx.coordinator,
          session: ctx.session!,
        );
        final cancelled = StreamIterator(repo.watchOrders());
        expect(await cancelled.moveNext(), isTrue);
        final joining = repo.getOrders();
        await cancelled.cancel();
        expect(release.isCompleted, isFalse);
        release.complete();
        expect(
          (await joining as Ok<List<Order>, ExchangeFailure>).value,
          hasLength(2),
        );
        final owner = (await ctx.storage.readAuthoritativeOwner(
          ExchangeEnvironment.mainnet,
        ))!;
        expect(
          (await ctx.storage.readSyncState(
            environment: ExchangeEnvironment.mainnet,
            expectedOwner: owner,
          ))?.backfillComplete,
          isTrue,
        );
      },
    );

    test(
      'logout closes with a stale failure while the next page is blocked',
      () async {
        final ctx = await _openCache();
        addTearDown(ctx.dispose);
        final release = Completer<void>();
        CacheSessionKey? active = ctx.session;
        final repo = _repo(
          http: _OrderHttp((options) async {
            final page = _requestedPage(options);
            if (page == 2) await release.future;
            return _page([if (page <= 2) _numberedOrder(page)]);
          }),
          storage: ctx.storage,
          coordinator: ctx.coordinator,
          session: ctx.session!,
          readSession: () async => Ok(active),
        );
        final watcher = StreamIterator(repo.watchOrders());
        expect(await watcher.moveNext(), isTrue);
        expect(
          _snapshot(watcher.current).freshness,
          ExchangeOrdersFreshness.partial,
        );
        final joining = repo.getOrders();
        await pumpEventQueue();
        try {
          active = null;
          ctx.coordinator.retainOnlySession(null);
          expect(await watcher.moveNext(), isTrue);
          expect(
            watcher.current,
            isA<Err<ExchangeOrdersSnapshot, ExchangeFailure>>().having(
              (err) => err.failure,
              'failure',
              isA<ExchangeOperationStaleFailure>(),
            ),
          );
          expect(await watcher.moveNext(), isFalse);
        } finally {
          release.complete();
          await joining;
        }
      },
    );
  });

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
      final cachedValue = _snapshot(await repo.watchOrders().first);
      expect(cachedValue.freshness, ExchangeOrdersFreshness.cached);
      expect(listCalls, [1, 2]);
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

    test('display cache strips sensitive fields but authoritative detail returns the complete live order', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);
      const fields = {
        'paymentDescription': 'synthetic description',
        'referenceNumber': 'synthetic reference',
        'originName': 'synthetic sender',
        'originCedula': 'synthetic sender document',
        'beneficiaryName': 'synthetic recipient',
        'beneficiaryLabel': 'synthetic label',
        'beneficiaryAccountNumber': 'synthetic account',
        'beneficiaryETransferAddress': 'synthetic email',
        'lightningAddress': 'synthetic lightning address',
        'lightningInvoice': 'synthetic invoice',
        'bip21URI': 'synthetic BIP21',
        'lnUrl': 'synthetic LNURL',
        'securityQuestion': 'synthetic question',
        'securityAnswer': 'synthetic answer',
      };
      final wire = orderJsonFixture(
        orderType: 'Fiat Payment',
        overrides: {
          ...fields,
          'bitcoinTransactionId': 'synthetic-btc-transaction',
          'liquidTransactionId': 'synthetic-liquid-transaction',
          'payjoinDetails': {'txid': 'synthetic-payjoin-transaction'},
          'message': {
            'code': 'status-code',
            'message': 'synthetic private text',
          },
        },
      );
      var headOnly = false;
      final http = _OrderHttp((options) async {
        final data = options.data as Map<String, Object?>;
        if (data['method'] == 'getOrderSummary') {
          return _jsonResponse({'result': wire});
        }
        final page = ((data['params'] as Map)['paginator'] as Map)['page'];
        return _jsonResponse({
          'result': {
            'elements': [
              if (page == 1) ...[
                orderJsonFixture(orderId: 'head'),
                if (!headOnly) wire,
              ],
            ],
          },
        });
      });
      final repo = _repo(
        http: http,
        storage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session!,
      );

      Map<String, String?> sensitiveFields(FiatPaymentOrder order) => {
        'paymentDescription': order.paymentDescription,
        'referenceNumber': order.referenceNumber,
        'originName': order.originName,
        'originCedula': order.originCedula,
        'beneficiaryName': order.beneficiaryName,
        'beneficiaryLabel': order.beneficiaryLabel,
        'beneficiaryAccountNumber': order.beneficiaryAccountNumber,
        'beneficiaryETransferAddress': order.beneficiaryETransferAddress,
        'lightningAddress': order.lightningAddress,
        'lightningInvoice': order.lightningInvoice,
        'bip21URI': order.bip21URI,
        'lnUrl': order.lnUrl,
        'securityQuestion': order.securityQuestion,
        'securityAnswer': order.securityAnswer,
      };

      expect(await repo.getOrders(), isA<Ok<List<Order>, ExchangeFailure>>());
      headOnly = true;
      final sync = await repo.getOrders() as Ok<List<Order>, ExchangeFailure>;
      final requestCount = http.requests.length;
      final cache = _snapshot(await repo.watchOrders().first);
      expect(cache.freshness, ExchangeOrdersFreshness.cached);
      expect(http.requests, hasLength(requestCount));
      for (final orders in [sync.value, cache.orders]) {
        final order = orders.singleWhere(
          (o) => o.orderId == 'order-1',
        ) as FiatPaymentOrder;
        expect(sensitiveFields(order), {
          for (final field in fields.keys) field: null,
        });
        expect(order.recipientToDisplay, isNull);
        expect(order.message.message, isEmpty);
        expect(order.message.code, 'status-code');
        expect(order.bitcoinTransactionId, 'synthetic-btc-transaction');
        expect(order.liquidTransactionId, 'synthetic-liquid-transaction');
        expect(order.payjoinDetails?.txid, 'synthetic-payjoin-transaction');
      }
      final details =
          await repo.getOrder('order-1') as Ok<Order, ExchangeFailure>;
      final live = details.value as FiatPaymentOrder;
      expect(sensitiveFields(live), fields);
      expect(live.recipientToDisplay, fields['beneficiaryName']);
      expect(live.message.message, 'synthetic private text');
    });

    test(
      'a periodic sweep survives foreground list and detail writes',
      () async {
        final ctx = await _openCache();
        addTearDown(ctx.dispose);
        final owner =
            await ctx.storage.readAuthoritativeOwner(
              ExchangeEnvironment.mainnet,
            ) ??
            fail('Expected a cache owner');
        final initial = DateTime.utc(2026, 7, 5);
        var now = initial;
        final enteredTail = Completer<void>();
        final releaseTail = Completer<void>();
        final reachedEnd = Completer<void>();
        var headAmount = 100;
        final repo = _repo(
          http: _OrderHttp((options) async {
            final data = options.data as Map<String, Object?>;
            if (data['method'] == 'getOrderSummary') {
              return _jsonResponse({
                'result': orderJsonFixture(
                  orderId: 'detail',
                  overrides: {'payinAmount': 300},
                ),
              });
            }
            final page = _requestedPage(options);
            if (now != initial && page == 2 && !enteredTail.isCompleted) {
              enteredTail.complete();
              await releaseTail.future;
            }
            if (now != initial && page == 3 && !reachedEnd.isCompleted) {
              reachedEnd.complete();
            }
            return _page(switch (page) {
              1 => [
                orderJsonFixture(
                  orderId: 'head',
                  overrides: {'payinAmount': headAmount},
                ),
              ],
              2 => [orderJsonFixture(orderId: 'detail')],
              _ => [],
            });
          }),
          storage: ctx.storage,
          coordinator: ctx.coordinator,
          session: ctx.session ?? fail('Expected a seeded test session'),
        );

        await withClock(Clock(() => now), () async {
          expect(
            await repo.getOrders(),
            isA<Ok<List<Order>, ExchangeFailure>>(),
          );
          now = initial.add(const Duration(hours: 25));
          expect(
            await repo.getOrders(),
            isA<Ok<List<Order>, ExchangeFailure>>(),
          );
          try {
            await enteredTail.future.timeout(const Duration(seconds: 3));
            headAmount = 200;
            final list = await repo.getOrders().timeout(
              const Duration(seconds: 3),
            ) as Ok<List<Order>, ExchangeFailure>;
            expect(
              list.value.singleWhere((o) => o.orderId == 'head').payinAmount,
              200,
            );
            expect(
              await repo.getOrder('detail'),
              isA<Ok<Order, ExchangeFailure>>(),
            );
          } finally {
            releaseTail.complete();
          }

          await reachedEnd.future.timeout(const Duration(seconds: 3));
          OrderSyncStateSnapshot? state;
          for (var attempt = 0; attempt < 10; attempt++) {
            await pumpEventQueue();
            state = await ctx.storage.readSyncState(
              environment: ExchangeEnvironment.mainnet,
              expectedOwner: owner,
            );
            if (state?.lastFullReconcileAtMs == now.millisecondsSinceEpoch) {
              break;
            }
          }
          expect(state?.lastFullReconcileAtMs, now.millisecondsSinceEpoch);
          final cache = _snapshot(await repo.watchOrders().first);
          expect(cache.freshness, ExchangeOrdersFreshness.cached);
          expect(
            {
              for (final order in cache.orders)
                order.orderId: order.payinAmount,
            },
            {'head': 200, 'detail': 300},
          );
        });
      },
    );

    test(
      'a sweep overdue by more than 48 hours blocks the foreground read',
      () async {
        final ctx = await _openCache();
        addTearDown(ctx.dispose);
        final owner =
            await ctx.storage.readAuthoritativeOwner(
              ExchangeEnvironment.mainnet,
            ) ??
            fail('Expected a cache owner');
        var now = DateTime.utc(2026, 7, 5);
        final pages = <int>[];
        final repo = _repo(
          http: _OrderHttp((options) async {
            final page = _requestedPage(options);
            pages.add(page);
            return _page([if (page < 3) _numberedOrder(page)]);
          }),
          storage: ctx.storage,
          coordinator: ctx.coordinator,
          session: ctx.session ?? fail('Expected a seeded test session'),
        );
        await withClock(Clock(() => now), () async {
          expect(
            await repo.getOrders(),
            isA<Ok<List<Order>, ExchangeFailure>>(),
          );
          now = now.add(const Duration(hours: 48, milliseconds: 1));
          pages.clear();

          expect(
            await repo.getOrders(),
            isA<Ok<List<Order>, ExchangeFailure>>(),
          );

          expect(pages, [1, 2, 3]);
          final state = await ctx.storage.readSyncState(
            environment: ExchangeEnvironment.mainnet,
            expectedOwner: owner,
          );
          expect(state?.lastFullReconcileAtMs, now.millisecondsSinceEpoch);
        });
      },
    );

    test('a full sweep with rejected rows keeps old rows and retries only after the TTL', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);
      final owner = (await ctx.storage.readAuthoritativeOwner(
        ExchangeEnvironment.mainnet,
      ))!;
      var now = DateTime.utc(2026, 7, 5);
      var reject = false;
      Completer<void>? fullScanStarted;
      Completer<void>? releaseFullScan;
      final session = ctx.session ?? fail('Expected a seeded test session');
      final pages = <int>[];
      final http = _OrderHttp((options) async {
        final data = options.data as Map<String, Object?>;
        final page =
            ((data['params'] as Map)['paginator'] as Map)['page'] as int;
        pages.add(page);
        if (page == 2 && fullScanStarted != null) {
          fullScanStarted?.complete();
          await releaseFullScan?.future;
        }
        return _jsonResponse({
          'result': {
            'elements': switch (page) {
              1 => [orderJsonFixture(orderId: 'known-head')],
              2 when reject => [null],
              2 => [orderJsonFixture(orderId: 'old-tail')],
              _ => [],
            },
          },
        });
      });
      final repo = _repo(
        http: http,
        storage: ctx.storage,
        coordinator: ctx.coordinator,
        session: session,
      );

      await withClock(Clock(() => now), () async {
        expect(await repo.getOrders(), isA<Ok<List<Order>, ExchangeFailure>>());
        Future<OrderSyncStateSnapshot?> readState() =>
            ctx.storage.readSyncState(
              environment: ExchangeEnvironment.mainnet,
              expectedOwner: owner,
            );
        final initial = now;
        Future<void> expectPeriodicReconcile(
          DateTime previous, {
          bool concurrent = false,
        }) async {
          fullScanStarted = Completer<void>();
          releaseFullScan = Completer<void>();
          pages.clear();
          try {
            final visible = await Future.wait([
              repo.getOrders(),
              if (concurrent)
                _repo(
                  http: http,
                  storage: ctx.storage,
                  coordinator: ctx.coordinator,
                  session: session,
                ).getOrders(),
            ]).timeout(const Duration(seconds: 3));
            for (final reply in visible) {
              expect(
                (reply as Ok<List<Order>, ExchangeFailure>).value.map(
                  (order) => order.orderId,
                ),
                contains('old-tail'),
              );
            }
            await fullScanStarted?.future.timeout(const Duration(seconds: 3));
            expect(pages, [1, if (concurrent) 1, 1, 2]);
            expect(
              (await readState())?.lastFullReconcileAtMs,
              previous.millisecondsSinceEpoch,
            );
          } finally {
            releaseFullScan?.complete();
          }
          for (var attempt = 0; attempt < 10; attempt++) {
            await pumpEventQueue();
            if ((await readState())?.lastFullReconcileAtMs ==
                now.millisecondsSinceEpoch) {
              break;
            }
          }
          expect(
            (await readState())?.lastFullReconcileAtMs,
            now.millisecondsSinceEpoch,
          );
          expect(pages, [1, if (concurrent) 1, 1, 2, 3]);
        }

        reject = true;
        now = now.add(const Duration(hours: 25));
        await expectPeriodicReconcile(initial, concurrent: true);
        final state = await readState();
        expect(state?.hadRejectedRows, isTrue);
        expect(state?.reconcileRequired, isFalse);

        final reconciledAt = now;
        now = reconciledAt.add(const Duration(hours: 24));
        pages.clear();
        final boundary =
            await repo.getOrders() as Ok<List<Order>, ExchangeFailure>;
        await pumpEventQueue();
        expect(pages, [1], reason: 'exactly 24 hours does not expire the TTL');
        expect(
          boundary.value.map((order) => order.orderId),
          contains('old-tail'),
        );

        now = reconciledAt.subtract(const Duration(milliseconds: 1));
        await expectPeriodicReconcile(reconciledAt);

        // An incompatible payload still needs a blocking full reconciliation.
        await ctx.db.customStatement(
          'UPDATE exchange_order_sync_state SET payload_version = 0',
        );
        fullScanStarted = null;
        releaseFullScan = null;
        pages.clear();
        expect(await repo.getOrders(), isA<Ok<List<Order>, ExchangeFailure>>());
        expect(pages, [1, 2, 3]);
      });
    });

    test(
      'permanently malformed head does not re-arm full reconciliation',
      () async {
        final ctx = await _openCache();
        addTearDown(ctx.dispose);
        final pages = <int>[];
        final http = _OrderHttp((options) async {
          final data = options.data as Map<String, Object?>;
          final page =
              ((data['params'] as Map)['paginator'] as Map)['page'] as int;
          pages.add(page);
          return _jsonResponse({
            'result': {
              'elements': switch (page) {
                1 => [null, orderJsonFixture(orderId: 'known-head')],
                2 => [orderJsonFixture(orderId: 'junction')],
                3 => [orderJsonFixture(orderId: 'older-tail')],
                _ => [],
              },
            },
          });
        });
        final repo = _repo(
          http: http,
          storage: ctx.storage,
          coordinator: ctx.coordinator,
          session: ctx.session!,
        );
        expect(await repo.getOrders(), isA<Ok<List<Order>, ExchangeFailure>>());
        expect(pages, [1, 2, 3, 4]);
        for (var attempt = 0; attempt < 3; attempt++) {
          pages.clear();
          expect(
            await repo.getOrders(),
            isA<Ok<List<Order>, ExchangeFailure>>(),
          );
          expect(pages, [1, 2]);
        }
        final owner = (await ctx.storage.readAuthoritativeOwner(
          ExchangeEnvironment.mainnet,
        ))!;
        final state = await ctx.storage.readSyncState(
          environment: ExchangeEnvironment.mainnet,
          expectedOwner: owner,
        );
        expect(state?.hadRejectedRows, isTrue);
        expect(state?.reconcileRequired, isFalse);
      },
    );

    test('authoritative order reads repair old terminal guards (even with the same expiry deadline)', () async {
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
        if (data['method'] == 'listOrderSummaries') {
          final page = ((data['params'] as Map)['paginator'] as Map)['page'];
          return _jsonResponse({
            'result': {
              'elements': [
                if (page == 1)
                  for (final id in ['o-term', 'o-exp'])
                    _orderAt(
                      id: id,
                      orderNumber: 10,
                      createdAt: '2026-07-01T12:00:00.000Z',
                      orderStatus: 'In progress',
                    ),
              ],
            },
          });
        }
        final id = (data['params'] as Map)['orderId'] as String;
        if (id == 'o-term') {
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
        return _jsonResponse({
          'result': _orderAt(
            id: 'o-exp',
            orderNumber: 11,
            createdAt: '2026-07-01T12:00:00.000Z',
            orderStatus: 'In progress',
            payinStatus: 'In progress',
            payoutStatus: 'Not started',
          ),
        });
      });

      final repo = _repo(
        http: http,
        storage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session!,
      );

      final termResult = await repo.getOrder('o-term');
      expect(termResult, isA<Ok<Order, ExchangeFailure>>());

      final expResult = await repo.refreshBuyOrder('o-exp');
      expect(expResult, isA<Ok<BuyOrder, ExchangeFailure>>());
      final guardsAfter = await ctx.storage.readGuards(
        environment: ExchangeEnvironment.mainnet,
        scope: ExchangeOrderCacheStorage.ordersScope,
        expectedOwner: owner,
      );
      expect(guardsAfter, isEmpty);
      final cached = await ctx.storage.readOrdersSnapshot(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
      );
      expect(
        cached?.rows.map((o) => o.orderId),
        unorderedEquals(['o-exp', 'o-term']),
      );
      final displayed =
          await repo.getOrders() as Ok<List<Order>, ExchangeFailure>;
      expect(
        displayed.value.map((o) => o.orderId),
        unorderedEquals(['o-exp', 'o-term']),
      );
    });

    group('refresh after this session saw the order end', () {
      Future<Result<BuyOrder, ExchangeFailure>> refreshAfterSeeing(
        String seenStatus,
      ) async {
        final ctx = await _openCache();
        addTearDown(ctx.dispose);
        final http = _OrderHttp((options) async {
          final data = options.data as Map<String, Object?>;
          if (data['method'] == 'getOrderSummary') {
            return _jsonResponse({
              'result': {
                'element': _orderAt(
                  id: 'o-1',
                  orderNumber: 1,
                  createdAt: '2026-07-01T12:00:00.000Z',
                  orderStatus: seenStatus,
                  payinStatus: 'Not started',
                  payoutStatus: 'Not started',
                ),
              },
            });
          }
          return _jsonResponse({
            'result': _orderAt(
              id: 'o-1',
              orderNumber: 1,
              createdAt: '2026-07-01T12:00:00.000Z',
              orderStatus: 'Awaiting confirmation',
              payinStatus: 'Not started',
              payoutStatus: 'Not started',
              confirmationDeadline: '2026-07-01T12:30:00.000Z',
            ),
          });
        });
        final repo = _repo(
          http: http,
          storage: ctx.storage,
          coordinator: ctx.coordinator,
          session: ctx.session!,
        );
        expect(
          await repo.getOrder('o-1'),
          isA<Ok<Order, ExchangeFailure>>().having(
            (r) => r.value.orderStatus.value,
            'orderStatus',
            seenStatus,
          ),
        );
        return repo.refreshBuyOrder('o-1');
      }

      for (final seen in ['Expired', 'Payment deadline expired']) {
        test('a new price renews an order seen as $seen', () async {
          expect(
            await refreshAfterSeeing(seen),
            isA<Ok<BuyOrder, ExchangeFailure>>().having(
              (r) => r.value.orderStatus,
              'orderStatus',
              OrderStatus.awaitingConfirmation,
            ),
          );
        });
      }

      test('nothing reopens an order seen cancelled', () async {
        expect(
          await refreshAfterSeeing('Canceled'),
          isA<Err<BuyOrder, ExchangeFailure>>().having(
            (r) => r.failure,
            'failure',
            isA<ExchangeOperationStaleFailure>(),
          ),
        );
      });
    });

    test('in-flight detail and subsequent conflicting refresh cannot reopen a locally confirmed terminal order', () async {
      final ctx = await _openCache();
      addTearDown(ctx.dispose);
      final arrived = Completer<void>();
      final release = Completer<void>();
      final http = _OrderHttp((options) async {
        final data = options.data as Map<String, Object?>;
        final method = data['method'];
        if (method == 'getOrderSummary') {
          arrived.complete();
          await release.future;
        }
        return _jsonResponse({
          'result': orderJsonFixture(
            orderStatus: method == 'confirmOrderSummary'
                ? 'Completed'
                : 'In progress',
          ),
        });
      });
      final repo = _repo(
        http: http,
        storage: ctx.storage,
        coordinator: ctx.coordinator,
        session: ctx.session!,
      );
      final pending = repo.getOrder('order-1');
      await arrived.future;
      try {
        expect(
          await repo.confirmBuyOrder('order-1'),
          isA<WriteDone<BuyOrder>>(),
        );
      } finally {
        release.complete();
      }
      expect(
        await pending,
        isA<Err<Order, ExchangeFailure>>().having(
          (r) => r.failure,
          'failure',
          isA<ExchangeOperationStaleFailure>(),
        ),
      );
      expect(
        await repo.refreshBuyOrder('order-1'),
        isA<Err<BuyOrder, ExchangeFailure>>().having(
          (r) => r.failure,
          'failure',
          isA<ExchangeOperationStaleFailure>(),
        ),
      );
      final owner = (await ctx.storage.readAuthoritativeOwner(
        ExchangeEnvironment.mainnet,
      ))!;
      final guards = await ctx.storage.readGuards(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.ordersScope,
      );
      expect(guards?['order-1']?.statusValue, OrderStatus.completed.value);
    });
  });
}
