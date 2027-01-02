import 'dart:async';

import 'package:bbx_api/bbx_api.dart' as bbx;
import 'package:bull_logger/bull_logger.dart';
import 'package:clock/clock.dart';
import 'package:primitives/primitives.dart';

import '../domain/catalog/exchange_catalog.dart';
import '../domain/entities/btc_network.dart';
import '../domain/entities/dca.dart';
import '../domain/entities/order.dart';
import '../domain/entities/sepa_payment_processor.dart';
import '../domain/exchange_call_result.dart';
import '../domain/exchange_environment.dart';
import '../domain/exchange_failure.dart';
import '../domain/exchange_orders.dart';
import '../domain/order_create_matching.dart' as matching;
import 'bbx_api_order_mapper.dart';
import 'btc_network_wire.dart';
import 'dca_frequency_wire.dart';
import 'exchange_call_classifier.dart';
import 'exchange_order_cache_coordinator.dart';
import 'order_cache_codec.dart';
import 'storage/exchange_order_cache_storage.dart';

typedef RunOrderOperation = Future<Result<T, ExchangeFailure>> Function<T>(
  Future<Result<T, ExchangeFailure>> Function(bbx.Bbx), {
  CacheSessionKey? expectedSession,
});

typedef ReadOrderCacheSession =
    Future<Result<CacheSessionKey?, ExchangeFailure>> Function();

final class BbxApiOrderRepository implements ExchangeOrders {
  static const _maximumPages = 1000;
  static const _maxBufferedHeadPages = 10;
  static const _maxIndividualPhaseBRefreshes = 100;
  static const _phaseBConcurrency = 8;
  static const _reconcileTtl = Duration(hours: 24);
  static const _blockingReconcileAge = Duration(hours: 48);

  final RunOrderOperation _read;
  final RunOrderOperation _write;
  final bool _isTestnet;
  final ExchangeOrderCacheStorage? _cacheStorage;
  final ExchangeOrderCacheCoordinator? _coordinator;
  final ReadOrderCacheSession? _readSession;

  BbxApiOrderRepository({
    required this._read,
    required this._write,
    required this._isTestnet,
    this._cacheStorage,
    this._coordinator,
    this._readSession,
  });

  ExchangeEnvironment get _environment =>
      _isTestnet ? ExchangeEnvironment.testnet : ExchangeEnvironment.mainnet;

  @override
  Future<Result<Order, ExchangeFailure>> getOrder(String orderId) =>
      _readSingleOrder<Order>(orderId);

  @override
  Future<Result<BuyOrder, ExchangeFailure>> refreshBuyOrder(String orderId) =>
      _readSingleOrder<BuyOrder>(orderId, refresh: true);

  @override
  Future<Result<SellOrder, ExchangeFailure>> refreshSellOrder(String orderId) =>
      _readSingleOrder<SellOrder>(orderId, refresh: true);

  @override
  Future<Result<FiatPaymentOrder, ExchangeFailure>> refreshPayOrder(
    String orderId,
  ) => _readSingleOrder<FiatPaymentOrder>(orderId, refresh: true);

  Future<Result<T, ExchangeFailure>> _readSingleOrder<T extends Order>(
    String orderId, {
    bool refresh = false,
  }) async {
    final coordinator = _coordinator;
    final resolved = await _resolveOrderSession();
    if (resolved case Err(:final failure)) return Err(failure);
    final session = (resolved as Ok<CacheSessionKey?, ExchangeFailure>).value;
    Future<Result<T, ExchangeFailure>> perform(int startSeq) async {
      if (session != null && !await _sessionStillMatches(session)) {
        return const Err(ExchangeOperationStaleFailure());
      }
      final preOwner = session == null ? null : await _readOwner(session);
      bbx.OrderSummary? rawSummary;
      final result = await _read((api) async {
        final reply = await (refresh
            ? api.orders.refreshOrderSummary(orderId)
            : api.orders.getOrderSummary(orderId));
        if (reply case Ok(:final value)) rawSummary = value;
        return _readOrder<T>(reply, refresh: refresh);
      }, expectedSession: session);
      if (result case Ok(:final value)) {
        if (value.orderId != orderId) {
          if (!refresh) {
            return const Err(ExchangeUnexpectedFailure('Order ID mismatch'));
          }
          if (_cacheStorage != null) {
            return const Err(ExchangeOrderLoadFailure());
          }
        }
        final capturedSummary = rawSummary;
        if (coordinator != null && session != null && capturedSummary != null) {
          final scope = _scope(session);
          final key = _entryKey(session, value.orderId);
          bool superseded() =>
              coordinator.isNewerWrite(key, startSeq) ||
              coordinator.contradictsOrderMirror(
                key,
                value.orderStatus,
                isTerminal: isOrderSummaryTerminal(capturedSummary),
              );
          // Do not lock the RPC. Recheck under the mutation lock before any
          // write-through so a racing confirm cannot be undone by this reply.
          return coordinator.runMutation(scope, () async {
            if (!await _sessionStillMatches(session)) {
              return const Err(ExchangeOperationStaleFailure());
            }
            // A refresh answered with the order open renews it, so an expiry
            // this session saw no longer contradicts the reply.
            if (refresh && !isOrderSummaryTerminal(capturedSummary)) {
              coordinator.liftExpiredMirrorOnRefresh(
                key,
                value.confirmationDeadline?.toUtc().millisecondsSinceEpoch,
              );
            }
            if (superseded()) {
              return const Err(ExchangeOperationStaleFailure());
            }
            final storage = _cacheStorage;
            final guard = terminalOrderGuardOf(value);
            final row = _buildVerifiedCachedRow(
              capturedSummary,
              fromListSync: false,
              updatedAtMs: clock.now().toUtc().millisecondsSinceEpoch,
            );
            final outcome = storage == null || preOwner == null || row == null
                ? null
                : await _safeRun(
                    () => storage.upsertSingleOrder(
                      environment: _environment,
                      expectedOwner: preOwner,
                      row: row,
                      guard: guard,
                      canCorrectTerminalGuard: () => !superseded(),
                    ),
                  );
            if (outcome == CacheWriteOutcome.ownerMismatch ||
                outcome == CacheWriteOutcome.refusedByGuard ||
                !await _sessionStillMatches(session) ||
                superseded()) {
              return const Err(ExchangeOperationStaleFailure());
            }
            final corrected =
                outcome == CacheWriteOutcome.correctedTerminalGuard;
            if (corrected || outcome == CacheWriteOutcome.committed) {
              coordinator.recordForegroundOrderWrites(scope, [value.orderId]);
            }
            if (corrected) {
              log.warning(
                'Live exchange order corrected a stored terminal guard',
              );
            }
            if (refresh || corrected) {
              final seq = coordinator.recordConfirmedMutation(
                key: key,
                entity: value,
                rank: orderStatusRank(value.orderStatus),
                guard: guard,
              );
              if (corrected || outcome == CacheWriteOutcome.committed) {
                coordinator.markPersisted(key, seq);
              }
            } else {
              if (guard != null) coordinator.mirrorGuard(key, guard);
              if (outcome == CacheWriteOutcome.committed && row != null) {
                coordinator.clearSupersededUnpersistedOverlay(
                  key,
                  startSeq: startSeq,
                  liveRank: orderStatusRank(value.orderStatus),
                  incomingDeadlineMs: row.confirmationDeadlineMs,
                );
              }
            }
            return result;
          });
        }
      }
      return result;
    }

    if (coordinator == null || session == null) return perform(0);
    return coordinator.runRead(perform);
  }

  @override
  Future<ExchangeWrite<BuyOrder>> confirmBuyOrder(String orderId) =>
      _orderWrite<BuyOrder>(
        'confirmBuyOrder',
        (api) => api.orders.confirmOrderSummary(orderId),
      );

  @override
  Future<ExchangeWrite<WithdrawOrder>> confirmWithdrawOrder(
    String orderId, {
    ({
      String recipientId,
      String email,
      String? securityQuestion,
      String? securityAnswer,
    })?
    interacUpdate,
  }) => _orderWrite<WithdrawOrder>(
    'confirmWithdrawOrder',
    (api) => api.orders.confirmOrderSummary(orderId),
    afterDone: (api) async {
      if (interacUpdate == null) return;
      final update = await api.recipients.updateInteracSecurityDetails(
        recipientId: interacUpdate.recipientId,
        email: interacUpdate.email,
        securityQuestion: interacUpdate.securityQuestion,
        securityAnswer: interacUpdate.securityAnswer,
      );
      if (update case Err()) {
        log.warning(
          'Withdrawal completed without updating Interac security details',
        );
      }
    },
  );

  @override
  Future<ExchangeWrite<Order>> cancelOrder(String orderId) =>
      _orderWrite<Order>(
        'cancelOrder',
        (api) => api.orders.cancelOrderSummary(orderId),
      );

  @override
  Future<ExchangeWrite<BuyOrder>> accelerateBuyOrder(String orderId) =>
      _orderWrite<BuyOrder>(
        'accelerateBuyOrder',
        (api) => api.orders.unbatchAndExpressOrder(orderId),
      );

  @override
  Future<ExchangeWrite<BuyOrder>> changeBuyPayout(
    String orderId, {
    required BtcNetwork network,
    required String destination,
    bool isInvoice = false,
    String? ownerName,
  }) => _orderWrite<BuyOrder>(
    'changeBuyPayout',
    (api) => api.orders.updateBitcoinPayoutMethod(
      orderId: orderId,
      network: BtcNetworkWire.orderNetwork(network),
      isOwner: ownerName == null,
      address: isInvoice ? null : destination,
      invoice: isInvoice ? destination : null,
      ownerFullName: ownerName,
    ),
  );

  @override
  Future<ExchangeWrite<BuyOrder>> placeBuyOrder({
    required String toAddress,
    required OrderAmount orderAmount,
    required FiatCurrency currency,
    required BtcNetwork network,
    required bool isOwner,
    String? ownerFullName,
    bool toInvoice = false,
    String? payjoinBip21,
  }) => _orderCreate(
    'placeBuyOrder',
    (api) => api.orders.createOrderBuy(
      fiatCurrency: currency.code,
      network: BtcNetworkWire.orderNetwork(network),
      isOwner: isOwner,
      ownerFullName: ownerFullName,
      address: payjoinBip21 == null && !toInvoice ? toAddress : null,
      bip21URI: payjoinBip21,
      invoice: toInvoice ? toAddress : null,
      fiatAmount: orderAmount.isFiat ? orderAmount.amount : null,
      bitcoinAmount: orderAmount.isBitcoin ? orderAmount.amount : null,
    ),
  );

  @override
  Future<Result<bool, ExchangeFailure>> canReceiveAtLightningAddress(
    String address, {
    required String orderId,
  }) => _read((api) async {
    final reply = await api.orders.validateLNPayAddress(
      lnPayAddress: address,
      orderId: orderId,
    );
    return switch (reply) {
      Ok() => const Ok(true),
      Err(failure: bbx.BbxRpcFailure()) => const Ok(false),
      Err(:final failure) => Err(_mapFailure(failure)),
    };
  });

  @override
  Future<ExchangeWrite<SellOrder>> placeSellOrder({
    required OrderAmount orderAmount,
    required FiatCurrency currency,
    required BtcNetwork network,
    bool usePayjoin = false,
  }) => _orderCreate(
    'placeSellOrder',
    (api) => api.orders.sellToBalance(
      fiatCurrency: currency.code,
      bitcoinNetwork: BtcNetworkWire.orderNetwork(network),
      usePayjoin: usePayjoin,
      fiatAmount: orderAmount.isFiat ? orderAmount.amount : null,
      bitcoinAmount: orderAmount.isBitcoin ? orderAmount.amount : null,
    ),
  );

  @override
  Future<ExchangeWrite<FiatPaymentOrder>> placePayOrder({
    required OrderAmount orderAmount,
    required String recipientId,
    required BtcNetwork network,
    String? paymentDescription,
    SepaPaymentProcessor? paymentProcessor,
    bool usePayjoin = false,
    String? securityQuestion,
    String? securityAnswer,
  }) => _orderCreate(
    'placePayOrder',
    (api) => api.orders.sellToRecipient(
      recipientId: recipientId,
      paymentProcessor: _sepaPaymentProcessor(paymentProcessor),
      bitcoinNetwork: BtcNetworkWire.orderNetwork(network),
      usePayjoin: usePayjoin,
      fiatAmount: orderAmount.isFiat ? orderAmount.amount : null,
      bitcoinAmount: orderAmount.isBitcoin ? orderAmount.amount : null,
      paymentDescription: paymentDescription?.isNotEmpty == true
          ? paymentDescription
          : null,
      securityQuestion: securityQuestion,
      securityAnswer: securityAnswer,
    ),
  );

  @override
  Future<ExchangeWrite<WithdrawOrder>> placeWithdrawalOrder({
    required double fiatAmount,
    required String recipientId,
    SepaPaymentProcessor? paymentProcessor,
    String? securityQuestion,
    String? securityAnswer,
  }) => _orderCreate(
    'placeWithdrawalOrder',
    (api) => api.orders.createWithdrawalOrder(
      fiatAmount: fiatAmount,
      recipientId: recipientId,
      paymentProcessor: _sepaPaymentProcessor(paymentProcessor),
      securityQuestion: securityQuestion,
      securityAnswer: securityAnswer,
    ),
  );

  @override
  Future<Result<Order?, ExchangeFailure>> getOrderByTxId(String txId) => _read(
    (api) async => switch (await _listOrderSummaries(
      api,
      matches: (summary) => orderSummaryMatchesTxId(summary, txId),
    )) {
      Ok(:final value) => switch (value.match) {
        final summary? => _mapOrder<Order>(summary),
        null when value.rejected => const Err(ExchangeOrderLoadFailure()),
        null => const Ok(null),
      },
      Err(:final failure) => Err(failure),
    },
  );

  @override
  Future<Result<Order?, ExchangeFailure>> findCreatedOrder(
    matching.OrderCreateSent sent,
    DateTime sentAt,
  ) => _read((api) async {
    var rejectedMapping = false;
    Order? found;
    final scan = await _listOrderSummaries(
      api,
      allowMissingCredential: false,
      matches: (summary) {
        switch (_mapOrder<Order>(summary)) {
          case Err():
            rejectedMapping = true;
          case Ok(:final value) when value.orderType == sent.type:
            found = matching.findCreatedOrder(sent, sentAt, [value]);
          case Ok():
            break;
        }
        return found != null;
      },
    );
    return switch (scan) {
      Err(:final failure) => Err(failure),
      Ok() when found != null => Ok(found),
      Ok(:final value) when value.rejected || rejectedMapping => const Err(
        ExchangeOrderLoadFailure(),
      ),
      Ok() => const Ok(null),
    };
  });

  Future<List<Order>?> _readCachedOrders(CacheSessionKey session) async {
    final storage = _cacheStorage;
    final coordinator = _coordinator;
    if (storage == null || coordinator == null) return null;
    final owner = await _readOwner(session);
    if (owner == null) return null;
    try {
      final snapshot = await storage.readOrdersSnapshot(
        environment: _environment,
        expectedOwner: owner,
      );
      if (snapshot == null || snapshot.syncState?.backfillComplete != true) {
        return null;
      }
      final decoded = <Order>[];
      var sawCorrupted = false;
      for (final row in snapshot.rows) {
        final summary = decodeCachedOrderSummary(row);
        if (summary == null) {
          sawCorrupted = true;
          continue;
        }
        switch (_mapOrder<Order>(summary)) {
          case Ok(:final value):
            decoded.add(value);
          case Err():
            sawCorrupted = true;
        }
      }
      if (sawCorrupted) {
        await _safeRun(
          () => storage.markReconcileRequired(
            environment: _environment,
            expectedOwner: owner,
          ),
        );
      }
      final scope = _scope(session);
      final guards = coordinator.mergedGuards(scope, snapshot.guards);
      final merged = coordinator.applyOrderDisplayOverlays(
        scope: scope,
        orders: decoded,
        guards: guards,
      );
      return _sliceOrders(merged);
    } on Exception {
      return null;
    } on StateError {
      return null;
    }
  }

  Future<Result<List<Order>, ExchangeFailure>> _getOrdersUncached({
    int? limit,
    int? offset,
    OrderType? type,
  }) => _read((api) async {
    final orders = <Order>[];
    switch (await _listOrderSummaries(api)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        for (final summary in value.orders) {
          switch (_mapOrder<Order>(summary)) {
            case Ok(value: final order):
              orders.add(order);
            case Err():
              continue;
          }
        }
    }
    return Ok(_sliceOrders(orders, type: type, offset: offset, limit: limit));
  });

  /// History is best-effort: preserve valid entries if one element is malformed.
  @override
  Future<Result<List<Order>, ExchangeFailure>> getOrders({
    int? limit,
    int? offset,
    OrderType? type,
  }) async {
    final storage = _cacheStorage;
    final coordinator = _coordinator;
    if (storage == null || coordinator == null) {
      return _getOrdersUncached(limit: limit, offset: offset, type: type);
    }
    final session = await _activeSession();
    if (session == null) {
      // Unauthenticated or non-active environment: delegate to network path so
      // credential errors / stale environment checks preserve exact semantics.
      return _getOrdersUncached(limit: limit, offset: offset, type: type);
    }
    final scope = _scope(session);
    final result = await coordinator.runOrderSyncFlight(
      scope,
      () => _syncOrders(
        session: session,
        storage: storage,
        coordinator: coordinator,
      ),
    );
    if (!await _sessionStillMatches(session)) {
      return const Err(ExchangeOperationStaleFailure());
    }
    return result.map(
      (all) => _sliceOrders(all, type: type, offset: offset, limit: limit),
    );
  }

  @override
  Stream<Result<ExchangeOrdersSnapshot, ExchangeFailure>> watchOrders() =>
      Stream.multi((listener) {
        StreamSubscription<List<Order>>? progress;
        var finished = false;
        listener.onCancel = () {
          finished = true;
          return progress?.cancel();
        };

        void finish(Result<ExchangeOrdersSnapshot, ExchangeFailure> result) {
          if (finished) return;
          finished = true;
          unawaited(progress?.cancel());
          listener.add(result);
          listener.close();
        }

        Future<void> run() async {
          try {
            final coordinator = _coordinator;
            final session = _cacheStorage == null || coordinator == null
                ? null
                : await _activeSession();
            if (finished) return;
            List<Order>? cached;
            var sawColdProgress = false;
            if (session != null && coordinator != null) {
              cached = await _readCachedOrders(session);
              if (!await _sessionStillMatches(session)) {
                finish(const Err(ExchangeOperationStaleFailure()));
                return;
              }
              if (finished) return;
              if (cached != null) {
                listener.addSync(
                  Ok(
                    ExchangeOrdersSnapshot(
                      orders: cached,
                      freshness: ExchangeOrdersFreshness.cached,
                    ),
                  ),
                );
              }
              if (finished) return;
              List<Order>? pending;
              var checking = false;
              Future<void> publishLatest() async {
                if (checking || finished) return;
                checking = true;
                try {
                  final matches = await _sessionStillMatches(session);
                  if (finished) return;
                  if (!matches) {
                    finish(const Err(ExchangeOperationStaleFailure()));
                  } else if (pending case final orders?) {
                    pending = null;
                    listener.addSync(
                      Ok(
                        ExchangeOrdersSnapshot(
                          orders: orders,
                          freshness: ExchangeOrdersFreshness.partial,
                        ),
                      ),
                    );
                  }
                } on Exception {
                  finish(const Err(ExchangeUnexpectedFailure()));
                } finally {
                  checking = false;
                  if (pending != null && !finished) {
                    unawaited(publishLatest());
                  }
                }
              }

              progress = coordinator
                  .subscribeOrderSyncProgress(_scope(session))
                  .listen((orders) {
                    sawColdProgress = true;
                    pending = orders;
                    unawaited(publishLatest());
                  }, onDone: () => unawaited(publishLatest()));
            }
            final result = await getOrders();
            if (finished) return;
            if (session != null && !await _sessionStillMatches(session)) {
              finish(const Err(ExchangeOperationStaleFailure()));
              return;
            }
            finish(switch (result) {
              Ok(:final value) => Ok(
                ExchangeOrdersSnapshot(
                  orders: value,
                  freshness: ExchangeOrdersFreshness.complete,
                ),
              ),
              Err(:final failure)
                  when !sawColdProgress &&
                      cached != null &&
                      (failure is ExchangeNetworkFailure ||
                          failure is ExchangeOrderLoadFailure) =>
                Ok(
                  ExchangeOrdersSnapshot(
                    orders: cached,
                    freshness: ExchangeOrdersFreshness.stale,
                    failure: failure,
                  ),
                ),
              Err(:final failure) => Err(failure),
            });
          } on Exception {
            finish(const Err(ExchangeUnexpectedFailure()));
          } catch (error, stackTrace) {
            if (finished) return;
            finished = true;
            unawaited(progress?.cancel());
            listener.addError(error, stackTrace);
            listener.close();
          }
        }

        unawaited(run());
      });

  Future<Result<List<Order>, ExchangeFailure>> _syncOrders({
    required CacheSessionKey session,
    required ExchangeOrderCacheStorage storage,
    required ExchangeOrderCacheCoordinator coordinator,
  }) => coordinator.runRead((startSeq) async {
    final owner = await _readOwner(session);
    if (owner == null) {
      // Cache unavailable / intermediate dev v1 DB: full network fallback
      // preserving session guards and confirmed overlays.
      return _degradedFullNetworkFallback(
        session: session,
        coordinator: coordinator,
        startSeq: startSeq,
      );
    }

    OrderSyncStateSnapshot? syncState;
    try {
      syncState = await storage.readSyncState(
        environment: _environment,
        expectedOwner: owner,
      );
    } on Exception {
      return _degradedFullNetworkFallback(
        session: session,
        coordinator: coordinator,
        startSeq: startSeq,
      );
    } on StateError {
      return _degradedFullNetworkFallback(
        session: session,
        coordinator: coordinator,
        startSeq: startSeq,
      );
    }

    final needsMode2 =
        syncState == null ||
        !syncState.backfillComplete ||
        syncState.reconcileRequired ||
        syncState.payloadVersion != exchangeOrderCachePayloadVersion ||
        _reconcileOverdue(syncState.lastFullReconcileAtMs);

    if (!needsMode2) {
      final mode1 = await _runMode1Incremental(
        session: session,
        owner: owner,
        storage: storage,
        coordinator: coordinator,
        startSeq: startSeq,
      );
      if (mode1 != null) {
        if (mode1 is Ok && _reconcileExpired(syncState.lastFullReconcileAtMs)) {
          _schedulePeriodicReconcile(session, owner, storage, coordinator);
        }
        return mode1;
      }
    } else {
      log.info(
        'Exchange order cache entering Mode 2: '
        'hasSyncState=${syncState != null} '
        'backfillComplete=${syncState?.backfillComplete} '
        'reconcileRequired=${syncState?.reconcileRequired} '
        'hadRejectedRows=${syncState?.hadRejectedRows} '
        'payloadVersion=${syncState?.payloadVersion}',
      );
    }

    return _runMode2FullReconcile(
      session: session,
      owner: owner,
      storage: storage,
      coordinator: coordinator,
      startSeq: startSeq,
      wasBackfillComplete: syncState?.backfillComplete ?? false,
    );
  });

  bool _reconcileExpired(int? lastFullReconcileAtMs) {
    final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
    return lastFullReconcileAtMs == null ||
        nowMs < lastFullReconcileAtMs ||
        nowMs - lastFullReconcileAtMs > _reconcileTtl.inMilliseconds;
  }

  // A periodic flight may be interrupted by app shutdown or a session change.
  // Do not keep deferring a sweep indefinitely on short sessions.
  bool _reconcileOverdue(int? lastFullReconcileAtMs) =>
      lastFullReconcileAtMs == null ||
      clock.now().millisecondsSinceEpoch - lastFullReconcileAtMs >
          _blockingReconcileAge.inMilliseconds;

  void _schedulePeriodicReconcile(
    CacheSessionKey session,
    CacheOwnerSnapshot owner,
    ExchangeOrderCacheStorage storage,
    ExchangeOrderCacheCoordinator coordinator,
  ) {
    void logStopped(Object error) => log.warning(
      'Periodic exchange reconciliation stopped: ${error.runtimeType}',
    );

    coordinator.schedulePeriodicOrderReconcile(_scope(session), (
      stillCurrent,
    ) async {
      try {
        if (!await _sessionStillMatches(session) || !stillCurrent()) return;
        final state = await storage.readSyncState(
          environment: _environment,
          expectedOwner: owner,
        );
        if (state == null ||
            !state.backfillComplete ||
            state.reconcileRequired ||
            state.payloadVersion != exchangeOrderCachePayloadVersion ||
            !_reconcileExpired(state.lastFullReconcileAtMs) ||
            !stillCurrent()) {
          return;
        }
        final result = await coordinator.runRead(
          (startSeq) => _runMode2FullReconcile(
            session: session,
            owner: owner,
            storage: storage,
            coordinator: coordinator,
            startSeq: startSeq,
            wasBackfillComplete: true,
            periodicStillCurrent: stillCurrent,
          ),
        );
        if (result case Err(:final failure) when stillCurrent()) {
          log.warning(
            'Periodic exchange reconciliation failed: ${failure.runtimeType}',
          );
        }
      } on Exception catch (error) {
        logStopped(error);
      } on StateError catch (error) {
        // The cache may have been closed by a session change while reading.
        logStopped(error);
      }
    });
  }

  /// Returns `null` when Mode 1 escalates to Mode 2 (head overflow > 10 pages
  /// or more than [_maxIndividualPhaseBRefreshes] open orders in Phase B).
  Future<Result<List<Order>, ExchangeFailure>?> _runMode1Incremental({
    required CacheSessionKey session,
    required CacheOwnerSnapshot owner,
    required ExchangeOrderCacheStorage storage,
    required ExchangeOrderCacheCoordinator coordinator,
    required int startSeq,
  }) async {
    final scope = _scope(session);
    final bufferedRows = <CachedOrderRow>[];
    final bufferedRanks = <String, int>{};
    final bufferedDeadlines = <String, int?>{};
    final liveMappedById = <String, Order>{};
    final seenIds = <String>{};
    var anyRejected = false;
    var reachedJunction = false;
    var emptyNoCred = false;
    var explicitEmptyAccount = false;
    var sqliteDegraded = false;

    final phaseA = await _read<void>((api) async {
      for (var page = 1; page <= _maxBufferedHeadPages; page++) {
        switch (await api.orders.listOrderSummaries(
          page: page,
          requireElements: true,
        )) {
          case Ok(:final value):
            for (final rejected in value.rejected) {
              log.severe(
                message: 'Error parsing order element',
                error: rejected,
                trace: StackTrace.current,
              );
            }
            var pageHadRejected = value.rejected.isNotEmpty;
            if (value.rawCount == 0) {
              reachedJunction = true;
              if (page == 1) explicitEmptyAccount = true;
              return const Ok(null);
            }
            // Check cache presence BEFORE upserting!
            final pageIds = [for (final s in value.orders) s.orderId];
            Set<String>? knownSyncedIds;
            try {
              knownSyncedIds = await storage.readListSyncedOrderIds(
                environment: _environment,
                expectedOwner: owner,
                candidateIds: pageIds,
              );
            } on Exception {
              sqliteDegraded = true;
              return const Ok(null);
            } on StateError {
              sqliteDegraded = true;
              return const Ok(null);
            }
            if (knownSyncedIds == null) {
              return const Err(ExchangeOperationStaleFailure());
            }

            final previousCount = seenIds.length;
            final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
            var validCountOnPage = 0;
            var allValidKnownOnPage = true;

            for (final summary in value.orders) {
              if (!seenIds.add(summary.orderId)) continue;
              final mapped = _mapOrder<Order>(summary);
              final row = _buildVerifiedCachedRow(
                summary,
                fromListSync: true,
                updatedAtMs: nowMs,
              );
              if (mapped is Err || row == null) {
                pageHadRejected = true;
                continue;
              }
              final mappedOrder = (mapped as Ok<Order, ExchangeFailure>).value;
              validCountOnPage++;
              if (!knownSyncedIds.contains(summary.orderId)) {
                allValidKnownOnPage = false;
              }
              bufferedRows.add(row);
              bufferedRanks[row.orderId] = orderStatusRank(
                mappedOrder.orderStatus,
              );
              bufferedDeadlines[row.orderId] = row.confirmationDeadlineMs;
              liveMappedById[row.orderId] = mappedOrder;
            }
            if (pageHadRejected) anyRejected = true;
            if (seenIds.length == previousCount && !pageHadRejected) {
              return const Err(ExchangeOrderLoadFailure());
            }
            if (validCountOnPage > 0 &&
                allValidKnownOnPage &&
                !pageHadRejected) {
              reachedJunction = true;
              return const Ok(null);
            }
          case Err(failure: bbx.BbxMissingCredentialFailure()) when page == 1:
            emptyNoCred = true;
            reachedJunction = true;
            return const Ok(null);
          case Err(:final failure):
            return Err(_mapListFailure(failure));
        }
      }
      return const Ok(null);
    }, expectedSession: session);

    if (phaseA case Err(:final failure)) return Err(failure);
    if (sqliteDegraded) {
      return _degradedFullNetworkFallback(
        session: session,
        coordinator: coordinator,
        startSeq: startSeq,
      );
    }
    if (emptyNoCred) {
      return const Ok(<Order>[]);
    }
    if (explicitEmptyAccount && bufferedRows.isEmpty && !anyRejected) {
      try {
        final failure = await _commitFullReconciliation(
          session: session,
          owner: owner,
          storage: storage,
          coordinator: coordinator,
          startSeq: startSeq,
          rows: const [],
          scannedIds: const {},
          liveRanks: const {},
          liveDeadlines: const {},
          anyRejected: false,
        );
        if (failure != null) return Err(failure);
      } on Exception {
        return _degradedFullNetworkFallback(
          session: session,
          coordinator: coordinator,
          startSeq: startSeq,
        );
      } on StateError {
        return _degradedFullNetworkFallback(
          session: session,
          coordinator: coordinator,
          startSeq: startSeq,
        );
      }
      return _readFinalOrdersFromCache(
        session: session,
        owner: owner,
        storage: storage,
        coordinator: coordinator,
        startSeq: startSeq,
        fallbackOnSqliteError: () => _degradedFullNetworkFallback(
          session: session,
          coordinator: coordinator,
          startSeq: startSeq,
        ),
      );
    }
    if (!reachedJunction) {
      log.info(
        'Exchange order cache Mode 1 escalating to Mode 2: '
        'junction not reached in $_maxBufferedHeadPages pages '
        '(buffered=${bufferedRows.length} anyRejected=$anyRejected)',
      );
      await _safeRun(
        () => storage.markReconcileRequired(
          environment: _environment,
          expectedOwner: owner,
          hadRejectedRows: anyRejected,
        ),
      );
      return null; // Escalate to Mode 2.
    }

    // Atomic junction commit.
    try {
      final failure = await coordinator.runMutation(scope, () async {
        final skipIds = _computeSyncSkipIds(
          coordinator: coordinator,
          scope: scope,
          startSeq: startSeq,
          liveRanks: bufferedRanks,
          liveDeadlines: bufferedDeadlines,
        );
        final outcome = await storage.commitIncrementalHead(
          environment: _environment,
          expectedOwner: owner,
          rows: bufferedRows,
          anyRejected: anyRejected,
          syncedAtMs: clock.now().millisecondsSinceEpoch,
          skipIds: skipIds,
        );
        if (outcome == CacheWriteOutcome.ownerMismatch) {
          return const ExchangeOperationStaleFailure();
        }
        coordinator.recordForegroundOrderWrites(
          scope,
          bufferedRanks.keys.where((id) => !skipIds.contains(id)),
        );
        for (final row in bufferedRows) {
          if (skipIds.contains(row.orderId)) continue;
          final key = _entryKey(session, row.orderId);
          if (!row.isTerminal) {
            if (row.confirmationDeadlineMs case final deadlineMs?) {
              coordinator.liftExpiredMirror(key, deadlineMs);
            }
          }
          final rank = bufferedRanks[row.orderId];
          if (rank != null) {
            coordinator.clearSupersededUnpersistedOverlay(
              key,
              startSeq: startSeq,
              liveRank: rank,
              incomingDeadlineMs: row.confirmationDeadlineMs,
            );
          }
        }
        return null;
      });
      if (failure != null) return Err(failure);
    } on Exception {
      // NEVER return partial head pages on SQLite failure: full network fallback.
      return _degradedFullNetworkFallback(
        session: session,
        coordinator: coordinator,
        startSeq: startSeq,
      );
    } on StateError {
      return _degradedFullNetworkFallback(
        session: session,
        coordinator: coordinator,
        startSeq: startSeq,
      );
    }

    // Phase B: refresh cached non-terminal orders not seen in Phase A.
    List<String>? openIds;
    try {
      openIds = await storage.readOpenOrderIds(
        environment: _environment,
        expectedOwner: owner,
      );
    } on Exception {
      return _degradedFullNetworkFallback(
        session: session,
        coordinator: coordinator,
        startSeq: startSeq,
      );
    } on StateError {
      return _degradedFullNetworkFallback(
        session: session,
        coordinator: coordinator,
        startSeq: startSeq,
      );
    }
    if (openIds == null) return const Err(ExchangeOperationStaleFailure());
    final toRefresh = [
      for (final id in openIds)
        if (!seenIds.contains(id)) id,
    ];
    if (toRefresh.length > _maxIndividualPhaseBRefreshes) {
      log.info(
        'Exchange order cache Mode 1 escalating to Mode 2: '
        'openOrdersToRefresh=${toRefresh.length} '
        '(totalOpen=${openIds.length} seenInPhaseA=${seenIds.length})',
      );
      await _safeRun(
        () => storage.markReconcileRequired(
          environment: _environment,
          expectedOwner: owner,
        ),
      );
      return null; // Escalate to Mode 2.
    }

    if (toRefresh.isNotEmpty) {
      final phaseBResult = await _runPhaseBRefreshes(
        session: session,
        owner: owner,
        storage: storage,
        coordinator: coordinator,
        startSeq: startSeq,
        orderIds: toRefresh,
        liveMappedById: liveMappedById,
      );
      switch (phaseBResult) {
        case Err(:final failure):
          return Err(failure);
        case Ok(value: true):
          return _degradedFullNetworkFallback(
            session: session,
            coordinator: coordinator,
            startSeq: startSeq,
          );
        case Ok(value: false):
          break;
      }
    }

    log.info(
      'Exchange order cache Mode 1 finished: '
      'buffered=${bufferedRows.length} openRefreshed=${toRefresh.length} '
      'anyRejected=$anyRejected',
    );
    return _readFinalOrdersFromCache(
      session: session,
      owner: owner,
      storage: storage,
      coordinator: coordinator,
      startSeq: startSeq,
      liveMappedById: liveMappedById,
      fallbackOnSqliteError: () => _degradedFullNetworkFallback(
        session: session,
        coordinator: coordinator,
        startSeq: startSeq,
      ),
    );
  }

  /// Returns `Ok(true)` if SQLite degraded during Phase B persistence (caller
  /// must fall back to full network scan instead of serving stale SQLite rows).
  Future<Result<bool, ExchangeFailure>> _runPhaseBRefreshes({
    required CacheSessionKey session,
    required CacheOwnerSnapshot owner,
    required ExchangeOrderCacheStorage storage,
    required ExchangeOrderCacheCoordinator coordinator,
    required int startSeq,
    required List<String> orderIds,
    required Map<String, Order> liveMappedById,
  }) => _read<bool>((api) async {
    final scope = _scope(session);
    var sqliteDegraded = false;
    for (var i = 0; i < orderIds.length; i += _phaseBConcurrency) {
      final batch = orderIds.sublist(
        i,
        (i + _phaseBConcurrency).clamp(0, orderIds.length),
      );
      final replies = await Future.wait([
        for (final id in batch) api.orders.getOrderSummary(id),
      ]);
      for (var j = 0; j < batch.length; j++) {
        final expectedId = batch[j];
        final reply = replies[j];
        switch (reply) {
          case Ok(:final value):
            if (value.orderId != expectedId) {
              await _safeRun(
                () => storage.markReconcileRequired(
                  environment: _environment,
                  expectedOwner: owner,
                  hadRejectedRows: true,
                ),
              );
              continue;
            }
            final mapped = _mapOrder<Order>(value);
            final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
            final row = _buildVerifiedCachedRow(
              value,
              fromListSync: false,
              updatedAtMs: nowMs,
            );
            if (mapped is Err || row == null) {
              await _safeRun(
                () => storage.markReconcileRequired(
                  environment: _environment,
                  expectedOwner: owner,
                  hadRejectedRows: true,
                ),
              );
              continue;
            }
            final mappedOrder = (mapped as Ok<Order, ExchangeFailure>).value;
            final liveRank = orderStatusRank(mappedOrder.orderStatus);
            final failure = await coordinator.runMutation(scope, () async {
              final skipIds = _computeSyncSkipIds(
                coordinator: coordinator,
                scope: scope,
                startSeq: startSeq,
                liveRanks: {value.orderId: liveRank},
                liveDeadlines: {value.orderId: row.confirmationDeadlineMs},
              );
              if (skipIds.contains(value.orderId)) return null;
              final outcome = await _safeRun(
                () => storage.upsertSingleOrder(
                  environment: _environment,
                  expectedOwner: owner,
                  row: row,
                ),
              );
              if (outcome == null) {
                sqliteDegraded = true;
              } else if (outcome == CacheWriteOutcome.ownerMismatch) {
                return const ExchangeOperationStaleFailure();
              } else if (outcome == CacheWriteOutcome.committed) {
                coordinator.recordForegroundOrderWrites(scope, [value.orderId]);
                liveMappedById[value.orderId] = mappedOrder;
                final key = _entryKey(session, value.orderId);
                if (!row.isTerminal) {
                  if (row.confirmationDeadlineMs case final deadlineMs?) {
                    coordinator.liftExpiredMirror(key, deadlineMs);
                  }
                }
                coordinator.clearSupersededUnpersistedOverlay(
                  key,
                  startSeq: startSeq,
                  liveRank: liveRank,
                  incomingDeadlineMs: row.confirmationDeadlineMs,
                );
              }
              return null;
            });
            if (failure != null) return Err(failure);
          case Err(:final failure):
            // Exhaustive switch on BbxFailure: only per-order RPC/format
            // failures (never session/credential errors) are skipped.
            switch (failure) {
              case bbx.BbxRpcFailure() || bbx.BbxResponseFormatFailure():
                final mappedFailure = _mapFailure(failure);
                if (mappedFailure is ExchangeSessionRejectedFailure ||
                    mappedFailure is ExchangeCredentialReadFailure ||
                    mappedFailure is ExchangeNotAuthenticatedFailure) {
                  return Err(mappedFailure);
                }
                await _safeRun(
                  () => storage.markReconcileRequired(
                    environment: _environment,
                    expectedOwner: owner,
                    hadRejectedRows: true,
                  ),
                );
              case bbx.BbxMissingCredentialFailure() ||
                  bbx.BbxCredentialUnavailableFailure() ||
                  bbx.BbxHttpFailure() ||
                  bbx.BbxTimeoutFailure() ||
                  bbx.BbxConnectionFailure() ||
                  bbx.BbxBadCertificateFailure() ||
                  bbx.BbxRequestCancelledFailure() ||
                  bbx.BbxTransformTimeoutFailure() ||
                  bbx.BbxTransportFailure() ||
                  bbx.BbxOutcomeUnknownFailure() ||
                  bbx.BbxOrderLimitFailure() ||
                  bbx.BbxConfidentialSepaInactiveFailure():
                return Err(_mapFailure(failure));
            }
        }
      }
    }
    return Ok(sqliteDegraded);
  }, expectedSession: session);

  Future<Result<List<Order>, ExchangeFailure>> _runMode2FullReconcile({
    required CacheSessionKey session,
    required CacheOwnerSnapshot owner,
    required ExchangeOrderCacheStorage storage,
    required ExchangeOrderCacheCoordinator coordinator,
    required int startSeq,
    required bool wasBackfillComplete,
    bool Function()? periodicStillCurrent,
  }) async {
    final scope = _scope(session);
    if (periodicStillCurrent == null) {
      await _safeRun(
        () => storage.markReconcileRequired(
          environment: _environment,
          expectedOwner: owner,
        ),
      );
    }

    final allRows = <CachedOrderRow>[];
    final allRanks = <String, int>{};
    final allDeadlines = <String, int?>{};
    final allMappedOrders = <Order>[];
    final liveMappedById = <String, Order>{};
    final scannedIds = <String>{};
    var anyRejected = false;
    var emptyNoCred = false;
    var sqliteDegraded = false;

    final scan = await _read<void>((api) async {
      for (var page = 1; page <= _maximumPages; page++) {
        if (periodicStillCurrent?.call() == false) {
          return const Err(ExchangeOperationStaleFailure());
        }
        switch (await api.orders.listOrderSummaries(
          page: page,
          requireElements: true,
        )) {
          case Ok(:final value):
            for (final rejected in value.rejected) {
              log.severe(
                message: 'Error parsing order element',
                error: rejected,
                trace: StackTrace.current,
              );
            }
            if (value.rejected.isNotEmpty) anyRejected = true;
            if (value.rawCount == 0) return const Ok(null);

            final previousLength = scannedIds.length;
            final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
            final pageRows = <CachedOrderRow>[];
            final pageRanks = <String, int>{};
            final pageDeadlines = <String, int?>{};

            for (final summary in value.orders) {
              if (!scannedIds.add(summary.orderId)) continue;
              final mapped = _mapOrder<Order>(summary);
              final row = _buildVerifiedCachedRow(
                summary,
                fromListSync: false,
                updatedAtMs: nowMs,
              );
              if (mapped case Ok(:final value)) {
                if (periodicStillCurrent == null) {
                  allMappedOrders.add(value);
                  liveMappedById[value.orderId] = value;
                }
                if (row != null) {
                  final rank = orderStatusRank(value.orderStatus);
                  pageRows.add(row);
                  pageRanks[row.orderId] = rank;
                  pageDeadlines[row.orderId] = row.confirmationDeadlineMs;
                  allRows.add(row);
                  allRanks[row.orderId] = rank;
                  allDeadlines[row.orderId] = row.confirmationDeadlineMs;
                } else {
                  anyRejected = true;
                }
              } else {
                anyRejected = true;
              }
            }
            if (scannedIds.length == previousLength && value.rejected.isEmpty) {
              return const Err(ExchangeOrderLoadFailure());
            }
            // Cold initial backfill: persist incrementally with from_list_sync = 0
            // so partial progress is visible if interrupted. Periodic reconcile
            // (wasBackfillComplete == true) buffers in memory until final commit.
            if (!wasBackfillComplete &&
                !sqliteDegraded &&
                pageRows.isNotEmpty) {
              try {
                final skipIds = _computeSyncSkipIds(
                  coordinator: coordinator,
                  scope: scope,
                  startSeq: startSeq,
                  liveRanks: pageRanks,
                  liveDeadlines: pageDeadlines,
                );
                final outcome = await storage.upsertColdBackfillPage(
                  environment: _environment,
                  expectedOwner: owner,
                  rows: pageRows,
                  skipIds: skipIds,
                );
                if (outcome == CacheWriteOutcome.ownerMismatch) {
                  return const Err(ExchangeOperationStaleFailure());
                }
              } on Exception {
                sqliteDegraded = true;
              } on StateError {
                sqliteDegraded = true;
              }
              if (!sqliteDegraded && (page == 1 || page % 5 == 0)) {
                final snapshot = await _safeRun(
                  () async => (
                    await storage.readOrdersSnapshot(
                      environment: _environment,
                      expectedOwner: owner,
                    ),
                  ),
                );
                if (snapshot case (final cache,)) {
                  if (cache == null || !await _sessionStillMatches(session)) {
                    return const Err(ExchangeOperationStaleFailure());
                  }
                  final guards = coordinator.mergedGuards(scope, cache.guards);
                  final orders = <Order>[];
                  for (final row in cache.rows) {
                    // A scanned but rejected row must not reveal an older
                    // cached version of that same order.
                    if (!allRanks.containsKey(row.orderId)) continue;
                    final summary = decodeCachedOrderSummary(row);
                    if (summary != null) {
                      if (_mapOrder<Order>(summary) case Ok(:final value)) {
                        orders.add(value);
                      }
                    }
                  }
                  final partial = coordinator
                      .applyOrderDisplayOverlays(
                        scope: scope,
                        orders: orders,
                        guards: guards,
                        startSeq: startSeq,
                      )
                      .where((order) {
                        final id = order.orderId;
                        return scannedIds.contains(id) &&
                            allRanks.containsKey(id) &&
                            !coordinator.contradictsOrderGuard(
                              key: _entryKey(session, id),
                              liveOrder: order,
                              guard: guards[id],
                              startSeq: startSeq,
                            );
                      })
                      .toList();
                  coordinator.publishOrderSyncProgress(scope, partial);
                }
              }
            }
          case Err(failure: bbx.BbxMissingCredentialFailure()) when page == 1:
            emptyNoCred = true;
            return const Ok(null);
          case Err(:final failure):
            return Err(_mapListFailure(failure));
        }
      }
      return const Err(ExchangeOrderLoadFailure());
    }, expectedSession: session);

    if (scan case Err(:final failure)) return Err(failure);
    if (emptyNoCred) return const Ok(<Order>[]);

    if (!sqliteDegraded) {
      try {
        final failure = await _commitFullReconciliation(
          session: session,
          owner: owner,
          storage: storage,
          coordinator: coordinator,
          startSeq: startSeq,
          rows: allRows,
          scannedIds: scannedIds,
          liveRanks: allRanks,
          liveDeadlines: allDeadlines,
          anyRejected: anyRejected,
          periodicStillCurrent: periodicStillCurrent,
        );
        if (failure != null) return Err(failure);
      } on Exception {
        sqliteDegraded = true;
      } on StateError {
        sqliteDegraded = true;
      }
    }

    if (periodicStillCurrent != null) {
      if (sqliteDegraded) {
        log.warning('Periodic exchange reconciliation could not update cache');
      }
      return const Ok(<Order>[]);
    }

    if (sqliteDegraded) {
      if (!await _sessionStillMatches(session)) {
        return const Err(ExchangeOperationStaleFailure());
      }
      // Complete in-memory list fetched to rawCount == 0 + session overlays.
      final guards = coordinator.mergedGuards(scope, const {});
      return Ok(
        coordinator.applyOrderDisplayOverlays(
          scope: scope,
          orders: allMappedOrders,
          guards: guards,
          startSeq: startSeq,
        ),
      );
    }

    log.info(
      'Exchange order cache Mode 2 finished: '
      'scanned=${scannedIds.length} cachedRows=${allRows.length} '
      'openRows=${allRows.where((r) => !r.isTerminal).length} '
      'anyRejected=$anyRejected sqliteDegraded=$sqliteDegraded',
    );
    return _readFinalOrdersFromCache(
      session: session,
      owner: owner,
      storage: storage,
      coordinator: coordinator,
      startSeq: startSeq,
      liveMappedById: liveMappedById,
      fallbackOnSqliteError: () async {
        final guards = coordinator.mergedGuards(scope, const {});
        return Ok(
          coordinator.applyOrderDisplayOverlays(
            scope: scope,
            orders: allMappedOrders,
            guards: guards,
            startSeq: startSeq,
          ),
        );
      },
    );
  }

  Future<ExchangeFailure?> _commitFullReconciliation({
    required CacheSessionKey session,
    required CacheOwnerSnapshot owner,
    required ExchangeOrderCacheStorage storage,
    required ExchangeOrderCacheCoordinator coordinator,
    required int startSeq,
    required List<CachedOrderRow> rows,
    required Set<String> scannedIds,
    required Map<String, int> liveRanks,
    required Map<String, int?> liveDeadlines,
    required bool anyRejected,
    bool Function()? periodicStillCurrent,
  }) {
    final scope = _scope(session);
    return coordinator.runMutation(scope, () async {
      if (!await _sessionStillMatches(session) ||
          periodicStillCurrent?.call() == false) {
        return const ExchangeOperationStaleFailure();
      }
      // A newer blocking sweep already reconciled this inventory. Do not
      // reintroduce rows that it removed, even if we scanned them earlier.
      if (periodicStillCurrent != null &&
          coordinator.hasForegroundOrderReconciliation(scope)) {
        return null;
      }
      final skipIds = _computeSyncSkipIds(
        coordinator: coordinator,
        scope: scope,
        startSeq: startSeq,
        liveRanks: liveRanks,
        liveDeadlines: liveDeadlines,
      );
      if (periodicStillCurrent != null) {
        skipIds.addAll(coordinator.foregroundOrderWritesDuringReconcile(scope));
      }
      final outcome = await storage.commitFullReconciliation(
        environment: _environment,
        expectedOwner: owner,
        rows: rows,
        scannedIds: scannedIds,
        skipIds: skipIds,
        anyRejected: anyRejected,
        reconciledAtMs: clock.now().millisecondsSinceEpoch,
      );
      if (outcome == CacheWriteOutcome.ownerMismatch) {
        return const ExchangeOperationStaleFailure();
      }
      if (periodicStillCurrent == null) {
        coordinator.recordForegroundOrderReconciliation(scope);
      }
      for (final row in rows) {
        if (skipIds.contains(row.orderId)) continue;
        final key = _entryKey(session, row.orderId);
        if (row.confirmationDeadlineMs case final deadlineMs?
            when !row.isTerminal) {
          coordinator.liftExpiredMirror(key, deadlineMs);
        }
        if (liveRanks[row.orderId] case final rank?) {
          coordinator.clearSupersededUnpersistedOverlay(
            key,
            startSeq: startSeq,
            liveRank: rank,
            incomingDeadlineMs: row.confirmationDeadlineMs,
          );
        }
      }
      return null;
    });
  }

  Future<Result<List<Order>, ExchangeFailure>> _readFinalOrdersFromCache({
    required CacheSessionKey session,
    required CacheOwnerSnapshot owner,
    required ExchangeOrderCacheStorage storage,
    required ExchangeOrderCacheCoordinator coordinator,
    required int startSeq,
    Map<String, Order> liveMappedById = const {},
    required Future<Result<List<Order>, ExchangeFailure>> Function()
    fallbackOnSqliteError,
  }) async {
    final scope = _scope(session);
    try {
      final snapshot = await storage.readOrdersSnapshot(
        environment: _environment,
        expectedOwner: owner,
      );
      if (snapshot == null) {
        return const Err(ExchangeOperationStaleFailure());
      }
      final guards = coordinator.mergedGuards(scope, snapshot.guards);
      final orders = <Order>[];
      final seenFromCache = <String>{};
      for (final row in snapshot.rows) {
        final summary = decodeCachedOrderSummary(row);
        if (summary == null) continue;
        if (_mapOrder<Order>(summary) case Ok(:final value)) {
          seenFromCache.add(value.orderId);
          // Prefer the full live-mapped Order when seen in this scan ONLY when
          // it does not contradict a durable guard, a newer mutation, or a
          // confirmed renewable-expiry renewal stored in SQLite.
          final live = liveMappedById[value.orderId];
          final key = _entryKey(session, value.orderId);
          final valueDeadline = value.confirmationDeadline;
          final liveDeadline = live?.confirmationDeadline;
          final cachedIsNewerRenewal =
              live != null &&
              isRenewableExpiredOrderStatus(live.orderStatus) &&
              !value.orderStatus.isTerminal &&
              valueDeadline != null &&
              liveDeadline != null &&
              valueDeadline.toUtc().millisecondsSinceEpoch >
                  liveDeadline.toUtc().millisecondsSinceEpoch;
          final liveAllowed =
              live != null &&
              !coordinator.isNewerWrite(key, startSeq) &&
              !cachedIsNewerRenewal &&
              !coordinator.contradictsOrderGuard(
                key: key,
                liveOrder: live,
                guard: guards[value.orderId],
                startSeq: startSeq,
              ) &&
              !(isPermanentTerminalOrderStatus(value.orderStatus) &&
                  isRenewableExpiredOrderStatus(live.orderStatus)) &&
              orderStatusRank(live.orderStatus) >=
                  orderStatusRank(value.orderStatus);
          orders.add(liveAllowed ? live : value);
        }
      }
      for (final MapEntry(key: id, value: live) in liveMappedById.entries) {
        if (seenFromCache.contains(id)) continue;
        final key = _entryKey(session, id);
        if (!coordinator.contradictsOrderGuard(
          key: key,
          liveOrder: live,
          guard: guards[id],
          startSeq: startSeq,
        )) {
          orders.add(live);
        }
      }
      return Ok(
        coordinator.applyOrderDisplayOverlays(
          scope: scope,
          orders: orders,
          guards: guards,
          startSeq: startSeq,
        ),
      );
    } on Exception {
      return fallbackOnSqliteError();
    } on StateError {
      return fallbackOnSqliteError();
    }
  }

  @override
  Future<ExchangeWrite<Dca>> createDca({
    required double amount,
    required FiatCurrency currency,
    required DcaBuyFrequency frequency,
    required BtcNetwork network,
    required String address,
  }) async {
    final result = await _write<ExchangeWrite<Dca>>((api) async {
      final write = await exchangeWrite<bbx.Dca, Dca>(
        'createDca',
        () => api.orderTriggers.createDca(
          amount: amount,
          currencyCode: currency.code,
          frequency: DcaFrequencyWire.toWire(frequency),
          recipientType: BtcNetworkWire.dcaRecipientType(network),
          address: address,
        ),
        _toDca,
      );
      return Ok(write);
    });
    return switch (result) {
      Ok(:final value) => value,
      Err(:final failure) => writeNotRun(failure),
    };
  }

  static Dca _toDca(bbx.Dca dca) {
    final amount = double.tryParse(dca.amountStr);
    final currency = switch (ExchangeCatalog.parse(dca.currencyCode)) {
      KnownCurrency(:final currency) => currency,
      UnknownCurrency() => null,
    };
    final nextPurchase = DateTime.tryParse(dca.nextRunAt);
    final frequency = dcaFrequencyFromWire(dca.recurringFrequency);
    final network = switch (BtcNetworkWire.parseRecipientType(
      dca.recipientType,
    )) {
      KnownBtcNetwork(:final network) => network,
      UnknownBtcNetwork() => null,
    };
    if (amount == null ||
        currency == null ||
        nextPurchase == null ||
        frequency == null ||
        network == null) {
      throw const _UnreadableDca();
    }
    return Dca(
      amount: amount,
      currency: currency,
      frequency: frequency,
      network: network,
      address: dca.address,
      nextPurchaseDate: nextPurchase,
    );
  }

  Result<T, ExchangeFailure> _readOrder<T extends Order>(
    Result<bbx.OrderSummary, bbx.BbxFailure> reply, {
    required bool refresh,
  }) {
    const invalid = ExchangeUnexpectedFailure('Invalid exchange order details');
    switch (reply) {
      case Ok(:final value):
        final order = _mapOrder<T>(value);
        return !refresh && order is Err ? const Err(invalid) : order;
      case Err(failure: bbx.BbxResponseFormatFailure()) when !refresh:
        return const Err(invalid);
      case Err(failure: bbx.BbxHttpFailure(status: 404)) when !refresh:
        return const Err(ExchangeUnexpectedFailure('Exchange order not found'));
      case Err(failure: bbx.BbxOrderLimitFailure(:final apiCode, :final code)):
        return Err(
          ExchangeOrderRejectedFailure(apiCode: apiCode, rpcCode: code),
        );
      case Err(:final failure):
        return Err(_mapFailure(failure));
    }
  }

  Future<ExchangeWrite<T>> _orderCreate<T extends Order>(
    String operation,
    Future<Result<bbx.OrderSummary, bbx.BbxFailure>> Function(bbx.Bbx) call,
  ) => _orderWrite<T>(operation, (api) async {
    final result = await call(api);
    if (result case Err(:final failure) when _isRefusal(failure)) {
      log.warning('Exchange order creation refused', error: '$failure');
    }
    return result;
  });

  static bool _isRefusal(bbx.BbxFailure failure) => switch (failure) {
    bbx.BbxRpcFailure() ||
    bbx.BbxOrderLimitFailure() ||
    bbx.BbxConfidentialSepaInactiveFailure() => true,
    bbx.BbxMissingCredentialFailure() ||
    bbx.BbxCredentialUnavailableFailure() ||
    bbx.BbxHttpFailure() ||
    bbx.BbxTimeoutFailure() ||
    bbx.BbxConnectionFailure() ||
    bbx.BbxBadCertificateFailure() ||
    bbx.BbxRequestCancelledFailure() ||
    bbx.BbxTransformTimeoutFailure() ||
    bbx.BbxTransportFailure() ||
    bbx.BbxOutcomeUnknownFailure() ||
    bbx.BbxResponseFormatFailure() => false,
  };

  Future<ExchangeWrite<T>> _orderWrite<T extends Order>(
    String operation,
    Future<Result<bbx.OrderSummary, bbx.BbxFailure>> Function(bbx.Bbx) call, {
    Future<void> Function(bbx.Bbx)? afterDone,
  }) async {
    final coordinator = _coordinator;
    final resolved = await _resolveOrderSession();
    if (resolved case Err(:final failure)) return writeNotRun<T>(failure);
    final session = (resolved as Ok<CacheSessionKey?, ExchangeFailure>).value;
    Future<ExchangeWrite<T>> perform() async {
      if (session != null && !await _sessionStillMatches(session)) {
        return writeNotRun<T>(const ExchangeOperationStaleFailure());
      }
      final preOwner = session == null ? null : await _readOwner(session);
      bbx.OrderSummary? rawSummary;
      final result = await _write<ExchangeWrite<T>>((api) async {
        final write = await exchangeWrite<bbx.OrderSummary, T>(
          operation,
          () async {
            final reply = await call(api);
            if (reply case Ok(:final value)) rawSummary = value;
            return reply;
          },
          (summary) =>
              switch (orderFromBbxApi(summary, isTestnet: _isTestnet)) {
                final T order => order,
                final other => throw _UnexpectedOrderType(other.runtimeType),
              },
        );
        if (write is WriteDone<T>) await afterDone?.call(api);
        return Ok(write);
      }, expectedSession: session);
      final outcome = switch (result) {
        Ok(:final value) => value,
        Err(:final failure) => writeNotRun<T>(failure),
      };
      // Best-effort cache write-through: NEVER alters WriteDone / WriteOutcomeUnknown!
      final capturedSummary = rawSummary;
      if (outcome is WriteDone<T> &&
          session != null &&
          capturedSummary != null) {
        try {
          await _recordOrderMutation(
            session: session,
            preOwner: preOwner,
            summary: capturedSummary,
            order: outcome.value,
          );
        } on Exception {
          // Swallow storage errors; financial write already succeeded.
        } on StateError {
          // Swallow storage errors; financial write already succeeded.
        }
      }
      return outcome;
    }

    if (coordinator == null || session == null) return perform();
    return coordinator.runMutation(_scope(session), perform);
  }

  Future<void> _recordOrderMutation({
    required CacheSessionKey session,
    required CacheOwnerSnapshot? preOwner,
    required bbx.OrderSummary summary,
    required Order order,
  }) async {
    final coordinator = _coordinator;
    if (coordinator == null) return;
    final key = _entryKey(session, order.orderId);
    final guard = terminalOrderGuardOf(order);
    final seq = coordinator.recordConfirmedMutation(
      key: key,
      entity: order,
      rank: orderStatusRank(order.orderStatus),
      guard: guard,
    );
    final storage = _cacheStorage;
    if (storage == null || preOwner == null) return;
    final row = _buildVerifiedCachedRow(
      summary,
      fromListSync: false,
      updatedAtMs: clock.now().toUtc().millisecondsSinceEpoch,
    );
    if (row == null) return;
    try {
      final writeOutcome = await storage.upsertSingleOrder(
        environment: _environment,
        expectedOwner: preOwner,
        row: row,
        guard: guard,
      );
      if (writeOutcome == CacheWriteOutcome.committed) {
        coordinator.markPersisted(key, seq);
      }
    } on Exception {
      // Unpersisted overlay stays active in coordinator.
    } on StateError {
      // Unpersisted overlay stays active in coordinator.
    }
  }

  /// Builds a [CachedOrderRow] and verifies that its minimized wire payload
  /// decodes AND maps cleanly through `_mapOrder` before persisting.
  CachedOrderRow? _buildVerifiedCachedRow(
    bbx.OrderSummary summary, {
    required bool fromListSync,
    required int updatedAtMs,
  }) {
    final row = cachedOrderRowOf(
      summary,
      fromListSync: fromListSync,
      updatedAtMs: updatedAtMs,
    );
    if (row == null) return null;
    final decoded = decodeCachedOrderSummary(row);
    if (decoded == null) return null;
    return switch (_mapOrder<Order>(decoded)) {
      Ok() => row,
      Err() => null,
    };
  }

  /// Excludes IDs mutated after [startSeq] as well as older unpersisted
  /// overlays whose lifecycle rank is strictly higher than the incoming live
  /// observation (unless a proven renewable-expiry renewal supersedes it).
  Set<String> _computeSyncSkipIds({
    required ExchangeOrderCacheCoordinator coordinator,
    required CacheScopeKey scope,
    required int startSeq,
    required Map<String, int> liveRanks,
    Map<String, int?> liveDeadlines = const {},
  }) {
    final skip = <String>{...coordinator.newerWriteIds(scope, startSeq)};
    final unpersisted = coordinator.unpersistedOverlays<Order>(scope);
    for (final MapEntry(key: id, value: overlay) in unpersisted.entries) {
      final liveRank = liveRanks[id];
      if (liveRank == null || startSeq < overlay.seq) {
        skip.add(id);
        continue;
      }
      if (liveRank < overlay.rank) {
        final supersededRenewable = coordinator
            .isRenewableExpiredOverlaySuperseded(
              (
                environment: scope.environment,
                epoch: scope.epoch,
                fingerprint: scope.fingerprint,
                scope: scope.scope,
                id: id,
              ),
              startSeq: startSeq,
              incomingDeadlineMs: liveDeadlines[id],
            );
        if (!supersededRenewable) skip.add(id);
      }
    }
    return skip;
  }

  Future<Result<List<Order>, ExchangeFailure>> _degradedFullNetworkFallback({
    required CacheSessionKey session,
    required ExchangeOrderCacheCoordinator coordinator,
    required int startSeq,
  }) async {
    final result = await _getOrdersUncached();
    if (result case Err()) return result;
    final orders = (result as Ok<List<Order>, ExchangeFailure>).value;
    final scope = _scope(session);
    final guards = coordinator.mergedGuards(scope, const {});
    return Ok(
      coordinator.applyOrderDisplayOverlays(
        scope: scope,
        orders: orders,
        guards: guards,
        startSeq: startSeq,
      ),
    );
  }

  Result<T, ExchangeFailure> _mapOrder<T extends Order>(
    bbx.OrderSummary summary,
  ) {
    try {
      final order = orderFromBbxApi(summary, isTestnet: _isTestnet);
      if (order is T) return Ok(order);
      return const Err(ExchangeOrderLoadFailure());
    } on FormatException catch (_, trace) {
      log.severe(
        message: 'Error mapping exchange order',
        error: 'FormatException',
        trace: trace,
      );
      return const Err(ExchangeOrderLoadFailure());
    }
  }

  Future<
    Result<
      ({List<bbx.OrderSummary> orders, bbx.OrderSummary? match, bool rejected}),
      ExchangeFailure
    >
  >
  _listOrderSummaries(
    bbx.Bbx api, {
    bool Function(bbx.OrderSummary)? matches,
    bool allowMissingCredential = true,
  }) async {
    final orders = <bbx.OrderSummary>[];
    final seen = <String>{};
    var hasRejected = false;
    for (var page = 1; page <= _maximumPages; page++) {
      switch (await api.orders.listOrderSummaries(
        page: page,
        requireElements: true,
      )) {
        case Ok(:final value):
          for (final rejected in value.rejected) {
            log.severe(
              message: 'Error parsing order element',
              error: rejected,
              trace: StackTrace.current,
            );
          }
          hasRejected = hasRejected || value.rejected.isNotEmpty;
          if (value.rawCount == 0) {
            return Ok((orders: orders, match: null, rejected: hasRejected));
          }
          final previousLength = seen.length;
          for (final summary in value.orders) {
            if (matches?.call(summary) ?? false) {
              return Ok((
                orders: const [],
                match: summary,
                rejected: hasRejected,
              ));
            }
            if (seen.add(summary.orderId) && matches == null) {
              orders.add(summary);
            }
          }
          if (seen.length == previousLength && value.rejected.isEmpty) {
            return const Err(ExchangeOrderLoadFailure());
          }
        case Err(failure: bbx.BbxMissingCredentialFailure()) when page == 1:
          return allowMissingCredential
              ? const Ok((orders: [], match: null, rejected: false))
              : const Err(ExchangeNotAuthenticatedFailure());
        case Err(:final failure):
          return Err(_mapListFailure(failure));
      }
    }
    return const Err(ExchangeOrderLoadFailure());
  }

  Future<Result<CacheSessionKey?, ExchangeFailure>>
  _resolveOrderSession() async {
    final readSession = _readSession;
    if (readSession == null) return const Ok(null);
    return switch (await readSession()) {
      Err(:final failure) => Err(failure),
      Ok(value: null) => const Err(ExchangeNotAuthenticatedFailure()),
      Ok(value: final value?) when value.environment != _environment =>
        const Err(ExchangeOperationStaleFailure()),
      Ok(:final value) => Ok(value),
    };
  }

  Future<CacheSessionKey?> _activeSession() async =>
      switch (await _resolveOrderSession()) {
        Ok(:final value) => value,
        Err() => null,
      };

  Future<bool> _sessionStillMatches(CacheSessionKey expected) async =>
      await _activeSession() == expected;

  Future<CacheOwnerSnapshot?> _readOwner(CacheSessionKey session) async {
    final storage = _cacheStorage;
    if (storage == null) return null;
    try {
      final owner = await storage.readAuthoritativeOwner(_environment);
      if (owner == null || owner.fingerprint != session.fingerprint) {
        return null;
      }
      return owner;
    } on Exception {
      return null;
    } on StateError {
      return null;
    }
  }

  Future<T?> _safeRun<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on Exception {
      return null;
    } on StateError {
      return null;
    }
  }

  CacheScopeKey _scope(CacheSessionKey session) => (
    environment: session.environment,
    epoch: session.epoch,
    fingerprint: session.fingerprint,
    scope: ExchangeOrderCacheStorage.ordersScope,
  );

  CacheEntryKey _entryKey(CacheSessionKey session, String orderId) => (
    environment: session.environment,
    epoch: session.epoch,
    fingerprint: session.fingerprint,
    scope: ExchangeOrderCacheStorage.ordersScope,
    id: orderId,
  );

  static List<Order> _sliceOrders(
    List<Order> orders, {
    OrderType? type,
    int? offset,
    int? limit,
  }) {
    final filtered = type == null
        ? orders
        : [
            for (final o in orders)
              if (o.orderType == type) o,
          ];
    if (limit == null && offset == null) return filtered;
    final start = (offset ?? 0).clamp(0, filtered.length);
    final end = limit == null
        ? filtered.length
        : (start + limit).clamp(start, filtered.length);
    return filtered.sublist(start, end);
  }

  static ExchangeFailure _mapListFailure(bbx.BbxFailure failure) =>
      switch (_mapFailure(failure)) {
        final ExchangeCredentialReadFailure failure => failure,
        final ExchangeSessionRejectedFailure failure => failure,
        _ => const ExchangeOrderLoadFailure(),
      };

  static bbx.SepaPaymentProcessor? _sepaPaymentProcessor(
    SepaPaymentProcessor? processor,
  ) => switch (processor) {
    null => null,
    SepaPaymentProcessor.regular => bbx.SepaPaymentProcessor.regular,
    SepaPaymentProcessor.confidential => bbx.SepaPaymentProcessor.confidential,
  };

  static ExchangeFailure _mapFailure(
    bbx.BbxFailure failure,
  ) => switch (failure) {
    bbx.BbxMissingCredentialFailure() =>
      const ExchangeNotAuthenticatedFailure(),
    bbx.BbxCredentialUnavailableFailure() =>
      const ExchangeCredentialReadFailure(),
    bbx.BbxHttpFailure(status: 401) => const ExchangeSessionRejectedFailure(),
    bbx.BbxConfidentialSepaInactiveFailure() =>
      const ExchangeConfidentialSepaInactiveFailure(),
    bbx.BbxOrderLimitFailure(:final bound, :final amount, :final currency) =>
      ExchangeOrderLimitFailure(
        switch (bound) {
          bbx.BbxOrderLimitBound.minimum => ExchangeOrderAmountBound.minimum,
          bbx.BbxOrderLimitBound.maximum => ExchangeOrderAmountBound.maximum,
        },
        amount,
        currency,
      ),
    bbx.BbxRpcFailure(:final apiCode, :final code) =>
      ExchangeOrderRejectedFailure(apiCode: apiCode, rpcCode: code),
    bbx.BbxTimeoutFailure() ||
    bbx.BbxConnectionFailure() ||
    bbx.BbxOutcomeUnknownFailure() => const ExchangeNetworkFailure(),
    bbx.BbxHttpFailure() ||
    bbx.BbxBadCertificateFailure() ||
    bbx.BbxRequestCancelledFailure() ||
    bbx.BbxTransformTimeoutFailure() ||
    bbx.BbxTransportFailure() ||
    bbx.BbxResponseFormatFailure() => const ExchangeOrderLoadFailure(),
  };
}

final class _UnexpectedOrderType implements Exception {
  final Type type;

  const _UnexpectedOrderType(this.type);

  @override
  String toString() => 'UnexpectedOrderType($type)';
}

final class _UnreadableDca implements Exception {
  const _UnreadableDca();

  @override
  String toString() => 'UnreadableDca';
}
