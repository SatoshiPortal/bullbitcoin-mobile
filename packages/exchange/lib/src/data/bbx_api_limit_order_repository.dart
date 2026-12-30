import 'dart:math';

import 'package:bbx_api/bbx_api.dart' as bbx;
import 'package:bull_logger/bull_logger.dart';
import 'package:clock/clock.dart';
import 'package:primitives/primitives.dart';

import '../domain/entities/limit_order.dart';
import '../domain/entities/limit_order_draft.dart';
import '../domain/entities/limit_order_rate.dart';
import '../domain/exchange_call_result.dart';
import '../domain/exchange_failure.dart';
import '../domain/exchange_limit_orders.dart';
import '../domain/order_create_matching.dart' as matching;
import 'exchange_call_classifier.dart';
import 'exchange_order_cache_coordinator.dart';
import 'limit_order_status_wire.dart';
import 'order_cache_codec.dart';
import 'storage/exchange_order_cache_storage.dart';

final class BbxApiLimitOrderRepository {
  static const _maximumPages = 1000;
  static const _pageSize = 50;

  final bbx.Bbx _api;
  final ExchangeOrderCacheStorage? _cacheStorage;
  final ExchangeOrderCacheCoordinator? _coordinator;
  final CacheSessionKey? _session;
  final Future<bool> Function()? _isCurrentSession;

  const BbxApiLimitOrderRepository(
    this._api, {
    this._cacheStorage,
    this._coordinator,
    this._session,
    this._isCurrentSession,
  });

  /// Instant local cache read of open limit orders for passive display only.
  static Future<Result<List<LimitOrder>, ExchangeFailure>> listActiveCached({
    required ExchangeOrderCacheStorage? storage,
    required ExchangeOrderCacheCoordinator? coordinator,
    required CacheSessionKey? session,
  }) async {
    if (storage == null || coordinator == null || session == null) {
      return const Ok(<LimitOrder>[]);
    }
    try {
      final owner = await storage.readAuthoritativeOwner(session.environment);
      if (owner == null || owner.fingerprint != session.fingerprint) {
        return const Ok(<LimitOrder>[]);
      }
      final snapshot = await storage.readCachedActiveLimitOrders(
        environment: session.environment,
        expectedOwner: owner,
      );
      if (snapshot == null) return const Ok(<LimitOrder>[]);
      final decoded = <LimitOrder>[];
      for (final row in snapshot.rows) {
        final wire = decodeCachedLimitOrder(row);
        if (wire == null) continue;
        try {
          decoded.add(_toLimitOrder(wire));
        } on FormatException {
          continue;
        }
      }
      final scope = _scopeOf(session);
      final guards = coordinator.mergedGuards(scope, snapshot.guards);
      final baseOrders = coordinator.isLimitSnapshotInvalidated(scope)
          ? const <LimitOrder>[]
          : decoded;
      return Ok(
        coordinator.applyLimitOrderDisplayOverlays(
          scope: scope,
          orders: baseOrders,
          guards: guards,
        ),
      );
    } on Exception {
      return const Ok(<LimitOrder>[]);
    } on StateError {
      return const Ok(<LimitOrder>[]);
    }
  }

  Future<bool> _recordRecoveredCreation(LimitOrder order) async {
    final storage = _cacheStorage;
    final coordinator = _coordinator;
    final session = _session;
    if (coordinator == null || session == null) return _sessionStillMatches();
    final scope = _scopeOf(session);
    return coordinator.runMutation<bool>(scope, () async {
      if (!await _sessionStillMatches()) return false;
      final key = _entryKeyOf(session, order.id);
      final guard = order.isOpen
          ? pendingCreateLimitOrderGuardOf(order.id)
          : terminalLimitOrderGuardOf(order);
      if (guard == null) return true;
      coordinator.recordConfirmedMutation(
        key: key,
        entity: order,
        rank: limitOrderStatusRank(order.status),
        guard: guard,
      );
      if (storage == null) return true;
      try {
        final owner = await _readOwner(session);
        if (owner == null) return true;
        await storage.upsertGuard(
          environment: session.environment,
          expectedOwner: owner,
          scope: ExchangeOrderCacheStorage.limitOrdersScope,
          guard: guard,
        );
      } on Exception {
        // In-memory mirror remains active for the session.
      } on StateError {
        // In-memory mirror remains active for the session.
      }
      return true;
    });
  }

  /// The orders that may still execute: active ones and ones whose status
  /// this build doesn't know, so an unknown status neither hides an order nor
  /// frees a slot of the open-order cap.
  Future<Result<List<LimitOrder>, ExchangeFailure>> listActive() async {
    final coordinator = _coordinator;
    final session = _session;
    Future<Result<List<LimitOrder>, ExchangeFailure>> perform(
      int startSeq,
    ) async {
      final owner = session == null ? null : await _readOwner(session);
      final result = await _guard(
        'list the active limit orders',
        ExchangeLimitOrderProblem.load,
        (api) =>
            api.orderTriggers.listLimitOrders(page: 1, pageSize: _pageSize),
        (orders) => orders.map(_toLimitOrder).toList(),
      );
      if (result case Err()) return result;
      final all = (result as Ok<List<LimitOrder>, ExchangeFailure>).value;
      final open = all.where((order) => order.isOpen).toList();
      if (coordinator == null || session == null) return Ok(open);
      final scope = _scopeOf(session);
      final persisted = owner == null
          ? const <String, OrderGuardRecord>{}
          : await _safeReadGuards(session, owner);
      if (!await _sessionStillMatches() ||
          coordinator.isScopeBlocked(scope, startSeq)) {
        return const Err(ExchangeOperationStaleFailure());
      }
      final guards = coordinator.mergedGuards(scope, persisted);
      for (final order in all) {
        final key = _entryKeyOf(session, order.id);
        final guard = terminalLimitOrderGuardOf(order);
        if (guard != null &&
            guards[order.id]?.kind == OrderGuardKind.pendingCreate &&
            !coordinator.isNewerWrite(key, startSeq)) {
          guards[order.id] = guard;
        }
      }
      // Page 1 is not proof of absence. Only the exhaustive read may replace
      // the snapshot, remove absent overlays or clear a cancel-all floor.
      return Ok(
        coordinator.applyLimitOrderDisplayOverlays(
          scope: scope,
          orders: open,
          guards: guards,
          startSeq: startSeq,
        ),
      );
    }

    if (coordinator == null || session == null) return perform(0);
    return coordinator.runRead(perform);
  }

  /// Strict exhaustive active limit-order scan returning both display orders
  /// and financial action authorization state (`canCreate`, `canCancelAll`).
  Future<Result<LimitOrderActiveSnapshot, ExchangeFailure>>
  listActiveAuthorized() async {
    final coordinator = _coordinator;
    final session = _session;

    Future<
      Result<
        ({List<bbx.LimitOrder> orders, bool duplicateContradiction}),
        ExchangeFailure
      >
    >
    scanAllPages() async {
      final rawOrders = <bbx.LimitOrder>[];
      final seenOpenById = <String, bool>{};
      var duplicateContradiction = false;
      for (var page = 1; page <= _maximumPages; page++) {
        final pageResult = await _guard(
          'list the active limit orders',
          ExchangeLimitOrderProblem.load,
          (api) => api.orderTriggers.listLimitOrders(
            page: page,
            pageSize: _pageSize,
            requireElements: true,
          ),
          (orders) => orders,
        );
        if (pageResult case Err(:final failure)) return Err(failure);
        final pageOrders =
            (pageResult as Ok<List<bbx.LimitOrder>, ExchangeFailure>).value;
        if (pageOrders.isEmpty) {
          return Ok((
            orders: rawOrders,
            duplicateContradiction: duplicateContradiction,
          ));
        }
        final previousCount = seenOpenById.length;
        for (final wire in pageOrders) {
          final status = limitOrderStatusFromWire(wire.status);
          final isOpen =
              status == LimitOrderStatus.active ||
              status == LimitOrderStatus.unknown;
          final priorOpen = seenOpenById[wire.limitOrderId];
          if (priorOpen != null) {
            if (priorOpen != isOpen) duplicateContradiction = true;
            continue;
          }
          seenOpenById[wire.limitOrderId] = isOpen;
          rawOrders.add(wire);
        }
        if (seenOpenById.length == previousCount) {
          return const Err(
            ExchangeLimitOrderFailure(
              ExchangeLimitOrderProblem.load,
              'duplicate limitOrderId page',
            ),
          );
        }
      }
      return const Err(
        ExchangeLimitOrderFailure(
          ExchangeLimitOrderProblem.load,
          'pagination cap reached',
        ),
      );
    }

    if (coordinator == null || session == null) {
      final scanned = await scanAllPages();
      if (scanned case Err(:final failure)) return Err(failure);
      final scanData =
          (scanned
                  as Ok<
                    ({
                      List<bbx.LimitOrder> orders,
                      bool duplicateContradiction,
                    }),
                    ExchangeFailure
                  >)
              .value;
      try {
        final openOrders = [
          for (final w in scanData.orders)
            if (_toLimitOrder(w) case final o when o.isOpen) o,
        ];
        return Ok(
          LimitOrderActiveSnapshot(
            orders: openOrders,
            effectiveOpenCount: openOrders.length,
            hasUnresolvedContradiction:
                _cacheStorage != null || scanData.duplicateContradiction,
          ),
        );
      } on FormatException {
        return const Err(
          ExchangeLimitOrderFailure(
            ExchangeLimitOrderProblem.load,
            'unreadable limit order',
          ),
        );
      }
    }

    return coordinator.runRead((startSeq) async {
      final scope = _scopeOf(session);
      final preOwner = await _readOwner(session);
      final scanned = await scanAllPages();
      if (scanned case Err(:final failure)) return Err(failure);
      final scanData =
          (scanned
                  as Ok<
                    ({
                      List<bbx.LimitOrder> orders,
                      bool duplicateContradiction,
                    }),
                    ExchangeFailure
                  >)
              .value;
      final rawOrders = scanData.orders;
      final duplicateContradiction = scanData.duplicateContradiction;

      if (coordinator.isScopeBlocked(scope, startSeq)) {
        return const Err(ExchangeOperationStaleFailure());
      }

      final mappedAll = <LimitOrder>[];
      final wireById = <String, bbx.LimitOrder>{};
      try {
        for (final wire in rawOrders) {
          mappedAll.add(_toLimitOrder(wire));
          wireById[wire.limitOrderId] = wire;
        }
      } on FormatException {
        return const Err(
          ExchangeLimitOrderFailure(
            ExchangeLimitOrderProblem.load,
            'unreadable limit order',
          ),
        );
      }

      Map<String, OrderGuardRecord>? persistedGuards;
      var guardStorageUnreadable = false;
      if (_cacheStorage != null) {
        if (preOwner == null) {
          guardStorageUnreadable = true;
        } else {
          persistedGuards = await _safeReadGuardsNullable(session, preOwner);
          if (persistedGuards == null) guardStorageUnreadable = true;
        }
      }
      final guards = coordinator.mergedGuards(
        scope,
        persistedGuards ?? const {},
      );

      // Inspect raw elements (before isOpen filtering) to convert any
      // `pending_create` guard whose order is now terminal into a `terminal`
      // guard.
      final guardUpdates = <OrderGuardRecord>[];
      for (final order in mappedAll) {
        if (!order.isOpen) {
          final terminalGuard = terminalLimitOrderGuardOf(order);
          if (terminalGuard != null &&
              guards[order.id]?.kind == OrderGuardKind.pendingCreate) {
            guardUpdates.add(terminalGuard);
            guards[order.id] = terminalGuard;
            coordinator.mirrorGuard(
              _entryKeyOf(session, order.id),
              terminalGuard,
            );
          }
        }
      }

      final liveOpen = [
        for (final o in mappedAll)
          if (o.isOpen) o,
      ];
      final liveOpenIds = {for (final o in liveOpen) o.id};

      // Probe any `pending_create` IDs still missing from the exhaustive scan.
      final missingPendingIds = [
        for (final MapEntry(key: id, value: g) in guards.entries)
          if (g.kind == OrderGuardKind.pendingCreate &&
              !liveOpenIds.contains(id))
            id,
      ];
      final stillMissingPending = <String>{};
      for (final missingId in missingPendingIds) {
        final probe = await _guard(
          'probe missing limit order',
          ExchangeLimitOrderProblem.load,
          (api) => api.orderTriggers.getLimitOrder(missingId),
          _toLimitOrder,
        );
        switch (probe) {
          case Ok(:final value):
            if (value.id != missingId) {
              // Server returned a mismatched ID: fail closed on this reservation.
              stillMissingPending.add(missingId);
            } else if (!value.isOpen) {
              final terminalGuard = terminalLimitOrderGuardOf(value);
              if (terminalGuard != null) {
                guardUpdates.add(terminalGuard);
                guards[missingId] = terminalGuard;
                coordinator.mirrorGuard(
                  _entryKeyOf(session, missingId),
                  terminalGuard,
                );
              }
            } else {
              // Server says active via get(), yet absent from exhaustive list.
              stillMissingPending.add(missingId);
            }
          case Err(
            failure: ExchangeLimitOrderFailure(
              problem: ExchangeLimitOrderProblem.notFound,
            ),
          ):
            // Explicit ERR_ORDTRG_LO404 clears the pending_create reservation.
            guards.remove(missingId);
            coordinator.removePendingCreateMirror(
              _entryKeyOf(session, missingId),
            );
            if (preOwner != null && _cacheStorage != null) {
              await _safeRun(
                () => _cacheStorage.deletePendingCreateGuard(
                  environment: session.environment,
                  expectedOwner: preOwner,
                  limitOrderId: missingId,
                ),
              );
            }
          case Err(:final failure)
              when failure is ExchangeSessionRejectedFailure ||
                  failure is ExchangeNotAuthenticatedFailure ||
                  failure is ExchangeCredentialReadFailure:
            return Err(failure);
          case Err():
            // Transient probe error: retain reservation & block authorization.
            stillMissingPending.add(missingId);
        }
      }

      if (coordinator.isScopeBlocked(scope, startSeq)) {
        return const Err(ExchangeOperationStaleFailure());
      }

      // Re-merge guards after awaits so any concurrent mutation is reflected.
      final finalGuards = coordinator.mergedGuards(scope, guards);

      // Clear stale non-terminal overlays for absent orders not protected by
      // `pending_create`.
      for (final id in coordinator.allOverlays<LimitOrder>(scope).keys) {
        if (!liveOpenIds.contains(id) &&
            finalGuards[id]?.kind != OrderGuardKind.pendingCreate) {
          coordinator.clearAbsentNonTerminalLimitOverlay(
            _entryKeyOf(session, id),
            startSeq: startSeq,
          );
        }
      }

      // Persist active snapshot best-effort if scope wasn't superseded by
      // cancelAll().
      if (preOwner != null &&
          _cacheStorage != null &&
          !coordinator.isScopeBlocked(scope, startSeq)) {
        final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
        final cacheRows = <CachedLimitOrderRow>[
          for (final order in liveOpen)
            if (wireById[order.id] case final wire?)
              ?cachedLimitOrderRowOf(wire, updatedAtMs: nowMs),
        ];
        final skipIds = coordinator.newerWriteIds(scope, startSeq);
        final outcome = await _safeRun(
          () => _cacheStorage.replaceLimitOrderSnapshot(
            environment: session.environment,
            expectedOwner: preOwner,
            rows: cacheRows,
            skipIds: skipIds,
            guardUpdates: guardUpdates,
          ),
        );
        if (outcome == CacheWriteOutcome.ownerMismatch) {
          return const Err(ExchangeOperationStaleFailure());
        }
        if (outcome == CacheWriteOutcome.committed) {
          coordinator.markLimitSnapshotSynced(scope, startSeq);
          for (final order in liveOpen) {
            coordinator.clearSupersededUnpersistedOverlay(
              _entryKeyOf(session, order.id),
              startSeq: startSeq,
              liveRank: limitOrderStatusRank(order.status),
            );
          }
        }
      }

      if (coordinator.isScopeBlocked(scope, startSeq)) {
        return const Err(ExchangeOperationStaleFailure());
      }

      final settledGuards = coordinator.mergedGuards(scope, finalGuards);
      final displayOrders = coordinator.applyLimitOrderDisplayOverlays(
        scope: scope,
        orders: liveOpen,
        guards: settledGuards,
        startSeq: startSeq,
      );

      // Only flag tombstone contradiction when the terminal guard already
      // existed before this scan started (not a concurrent cancel during scan).
      final tombstoneContradiction = liveOpenIds.any(
        (id) =>
            settledGuards[id]?.kind == OrderGuardKind.terminal &&
            !coordinator.isNewerWrite(_entryKeyOf(session, id), startSeq),
      );
      final pendingCreateIds = {
        for (final MapEntry(key: id, value: g) in settledGuards.entries)
          if (g.kind == OrderGuardKind.pendingCreate) id,
      };
      final effectiveOpenIds =
          {for (final o in displayOrders) o.id, ...pendingCreateIds}
            ..removeWhere(
              (id) => settledGuards[id]?.kind == OrderGuardKind.terminal,
            );

      return Ok(
        LimitOrderActiveSnapshot(
          orders: displayOrders,
          effectiveOpenCount: effectiveOpenIds.length,
          hasUnresolvedContradiction:
              guardStorageUnreadable ||
              duplicateContradiction ||
              tombstoneContradiction ||
              stillMissingPending.isNotEmpty,
        ),
      );
    });
  }

  /// The most recent page of limit orders, every status (newest first).
  /// Pure live 1-page network response — ZERO overlay injection or substitution.
  Future<Result<List<LimitOrder>, ExchangeFailure>> _listRecent() async {
    final coordinator = _coordinator;
    final session = _session;
    Future<Result<List<LimitOrder>, ExchangeFailure>> perform(
      int? startSeq,
    ) async {
      final preOwner = session == null ? null : await _readOwner(session);
      List<bbx.LimitOrder>? rawWire;
      final result = await _guard(
        'list the recent limit orders',
        ExchangeLimitOrderProblem.load,
        (api) async {
          final reply = await api.orderTriggers.listLimitOrders(
            requireElements: true,
          );
          if (reply case Ok(:final value)) rawWire = value;
          return reply;
        },
        (orders) => orders.map(_toLimitOrder).toList(),
      );
      if (result case Ok(:final value)
          when coordinator != null &&
              session != null &&
              startSeq != null &&
              rawWire != null) {
        // Only convert existing `pending_create` guards -> `terminal` when
        // terminal is observed; never grow the guard table for unrelated closed
        // orders and never remove `pending_create` on a non-terminal status.
        if (preOwner != null && _cacheStorage != null) {
          final scope = _scopeOf(session);
          final persisted = await _safeReadGuards(session, preOwner);
          final guards = coordinator.mergedGuards(scope, persisted);
          final guardUpdates = <OrderGuardRecord>[
            for (final o in value)
              if (!o.isOpen &&
                  guards[o.id]?.kind == OrderGuardKind.pendingCreate)
                ?terminalLimitOrderGuardOf(o),
          ];
          for (final g in guardUpdates) {
            coordinator.mirrorGuard(_entryKeyOf(session, g.itemId), g);
          }
          if (guardUpdates.isNotEmpty) {
            await _safeRun(
              () => _cacheStorage.upsertLimitOrders(
                environment: session.environment,
                expectedOwner: preOwner,
                rows: const [],
                guardUpdates: guardUpdates,
              ),
            );
          }
        }
      }
      return result;
    }

    if (coordinator == null || session == null) return perform(null);
    return coordinator.runRead((startSeq) => perform(startSeq));
  }

  Future<Result<LimitOrder?, ExchangeFailure>> findCreatedLimitOrder(
    LimitOrderDraft draft,
  ) async {
    switch (await _listRecent()) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        final found = matching.findCreatedLimitOrder(draft, value);
        if (found != null && !await _recordRecoveredCreation(found)) {
          return const Err(ExchangeOperationStaleFailure());
        }
        if (!await _sessionStillMatches()) {
          return const Err(ExchangeOperationStaleFailure());
        }
        return Ok(found);
    }
  }

  /// Pure live authoritative read — ZERO overlay or minimized SQLite substitution.
  Future<Result<LimitOrder, ExchangeFailure>> get(String id) async {
    final coordinator = _coordinator;
    final session = _session;
    if (coordinator == null || session == null) {
      return _guard(
        'read the limit order',
        ExchangeLimitOrderProblem.load,
        (api) => api.orderTriggers.getLimitOrder(id),
        _toLimitOrder,
      );
    }
    return coordinator.runRead((startSeq) async {
      final owner = await _readOwner(session);
      bbx.LimitOrder? rawWire;
      final result = await _guard(
        'read the limit order',
        ExchangeLimitOrderProblem.load,
        (api) async {
          final reply = await api.orderTriggers.getLimitOrder(id);
          if (reply case Ok(:final value)) rawWire = value;
          return reply;
        },
        _toLimitOrder,
      );
      if (result case Err()) return result;
      final order = (result as Ok<LimitOrder, ExchangeFailure>).value;
      if (_cacheStorage != null && order.id != id) {
        return const Err(
          ExchangeLimitOrderFailure(
            ExchangeLimitOrderProblem.load,
            'limit order id mismatch',
          ),
        );
      }
      final scope = _scopeOf(session);
      final key = _entryKeyOf(session, order.id);
      bool superseded() =>
          coordinator.isScopeBlocked(scope, startSeq) ||
          coordinator.isNewerWrite(key, startSeq) ||
          coordinator.contradictsLimitOrderMirror(key, order);
      return coordinator.runMutation(scope, () async {
        if (!await _sessionStillMatches() || superseded()) {
          return const Err(ExchangeOperationStaleFailure());
        }
        final terminalGuard = terminalLimitOrderGuardOf(order);
        final capturedWire = rawWire;
        final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
        final row = capturedWire == null
            ? null
            : cachedLimitOrderRowOf(capturedWire, updatedAtMs: nowMs);
        final outcome = row == null || owner == null || _cacheStorage == null
            ? null
            : await _safeRun(
                () => _cacheStorage.upsertLiveLimitOrder(
                  environment: session.environment,
                  expectedOwner: owner,
                  row: row,
                  guard: terminalGuard,
                  canCorrectTerminalGuard: () => !superseded(),
                ),
              );
        if (outcome == CacheWriteOutcome.ownerMismatch ||
            outcome == CacheWriteOutcome.refusedByGuard ||
            !await _sessionStillMatches() ||
            superseded()) {
          return const Err(ExchangeOperationStaleFailure());
        }
        if (outcome == CacheWriteOutcome.correctedTerminalGuard) {
          log.warning('Live limit order corrected a stored terminal guard');
          final seq = coordinator.recordConfirmedMutation(
            key: key,
            entity: order,
            rank: limitOrderStatusRank(order.status),
          );
          coordinator.markPersisted(key, seq);
        }
        if (terminalGuard != null) coordinator.mirrorGuard(key, terminalGuard);
        return Ok(order);
      });
    });
  }

  /// A create that may have reached the exchange without a readable answer,
  /// including a created order the app can't read, is [WriteOutcomeUnknown],
  /// never a plain failure the user could retry into a second order. A
  /// refusal keeps its code (see `limitOrderRefusalOf`).
  Future<ExchangeWrite<LimitOrder>> create(LimitOrderDraft draft) async {
    final coordinator = _coordinator;
    final session = _session;
    Future<ExchangeWrite<LimitOrder>> perform() async {
      final preOwner = session == null ? null : await _readOwner(session);
      bbx.LimitOrder? rawWire;
      final write = await exchangeWrite<bbx.LimitOrder, LimitOrder>(
        'create the limit order',
        () async {
          final reply = await _api.orderTriggers.addLimitOrder(
            limitPrice: draft.limitPrice.toStringAsFixed(
              draft.currency.decimals,
            ),
            fiatAmount: draft.fiatAmount.toStringAsFixed(
              draft.currency.decimals,
            ),
            currencyCode: draft.currency.code,
            estimatedBtcAmount: draft.estimatedBtcAmount.toStringAsFixed(8),
            address: draft.address,
          );
          if (reply case Ok(:final value)) rawWire = value;
          return reply;
        },
        _toLimitOrder,
      );
      final capturedWire = rawWire;
      if (write is WriteDone<LimitOrder> &&
          coordinator != null &&
          session != null &&
          capturedWire != null) {
        try {
          final order = write.value;
          final guard = order.isOpen
              ? pendingCreateLimitOrderGuardOf(order.id)
              : terminalLimitOrderGuardOf(order);
          await _recordLimitOrderMutations(
            session: session,
            preOwner: preOwner,
            coordinator: coordinator,
            orders: [(wire: capturedWire, domain: order, guard: guard)],
          );
        } on Exception {
          // Swallow storage errors; financial write already succeeded.
        } on StateError {
          // Swallow storage errors; financial write already succeeded.
        }
      }
      return write;
    }

    if (coordinator == null || session == null) return perform();
    return coordinator.runMutation(_scopeOf(session), perform);
  }

  Future<Result<LimitOrder, ExchangeFailure>> cancel(String id) async {
    final coordinator = _coordinator;
    final session = _session;
    Future<Result<LimitOrder, ExchangeFailure>> perform() async {
      final preOwner = session == null ? null : await _readOwner(session);
      bbx.LimitOrder? rawWire;
      final result = await _guard(
        'cancel the limit order',
        ExchangeLimitOrderProblem.cancel,
        (api) async {
          final reply = await api.orderTriggers.cancelLimitOrder(id);
          if (reply case Ok(:final value)) rawWire = value;
          return reply;
        },
        _toLimitOrder,
      );
      final capturedWire = rawWire;
      if (result case Ok(:final value)
          when coordinator != null &&
              session != null &&
              capturedWire != null &&
              (_cacheStorage == null || value.id == id)) {
        try {
          await _recordLimitOrderMutations(
            session: session,
            preOwner: preOwner,
            coordinator: coordinator,
            orders: [
              (
                wire: capturedWire,
                domain: value,
                guard: terminalLimitOrderGuardOf(value),
              ),
            ],
          );
        } on Exception {
          // Swallow storage errors; cancel already succeeded.
        } on StateError {
          // Swallow storage errors; cancel already succeeded.
        }
      }
      return result;
    }

    if (coordinator == null || session == null) return perform();
    return coordinator.runMutation(_scopeOf(session), perform);
  }

  Future<Result<List<LimitOrder>, ExchangeFailure>> cancelAll() async {
    final coordinator = _coordinator;
    final session = _session;
    Future<Result<List<LimitOrder>, ExchangeFailure>> perform() async {
      final preOwner = session == null ? null : await _readOwner(session);
      List<bbx.LimitOrder>? rawWire;
      final result = await _guard(
        'cancel every limit order',
        ExchangeLimitOrderProblem.cancel,
        (api) async {
          final reply = await api.orderTriggers.cancelAllLimitOrders();
          if (reply case Ok(:final value)) rawWire = value;
          return reply;
        },
        (orders) => orders.map(_toLimitOrder).toList(),
      );
      final capturedWires = rawWire;
      if (result case Ok(:final value)
          when coordinator != null &&
              session != null &&
              capturedWires != null) {
        try {
          final scope = _scopeOf(session);
          final floorSeq = coordinator.bumpScopeFloor(scope);
          final wireById = {for (final w in capturedWires) w.limitOrderId: w};
          await _recordLimitOrderMutations(
            session: session,
            preOwner: preOwner,
            coordinator: coordinator,
            clearAllActiveInCache: true,
            clearAllFloorSeq: floorSeq,
            orders: [
              for (final o in value)
                if (wireById[o.id] case final w?)
                  (wire: w, domain: o, guard: terminalLimitOrderGuardOf(o)),
            ],
          );
        } on Exception {
          // Swallow storage errors; cancelAll already succeeded.
        } on StateError {
          // Swallow storage errors; cancelAll already succeeded.
        }
      }
      return result;
    }

    if (coordinator == null || session == null) return perform();
    return coordinator.runMutation(_scopeOf(session), perform);
  }

  Future<void> _recordLimitOrderMutations({
    required CacheSessionKey session,
    required CacheOwnerSnapshot? preOwner,
    required ExchangeOrderCacheCoordinator coordinator,
    required List<
      ({bbx.LimitOrder wire, LimitOrder domain, OrderGuardRecord? guard})
    >
    orders,
    bool clearAllActiveInCache = false,
    int? clearAllFloorSeq,
  }) async {
    final seqById = <String, int>{};
    final guardUpdates = <OrderGuardRecord>[];
    final rows = <CachedLimitOrderRow>[];
    final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
    for (final entry in orders) {
      final key = _entryKeyOf(session, entry.domain.id);
      seqById[entry.domain.id] = coordinator.recordConfirmedMutation(
        key: key,
        entity: entry.domain,
        rank: limitOrderStatusRank(entry.domain.status),
        guard: entry.guard,
      );
      if (entry.guard case final guard?) guardUpdates.add(guard);
      final row = cachedLimitOrderRowOf(entry.wire, updatedAtMs: nowMs);
      if (row != null) rows.add(row);
    }
    final storage = _cacheStorage;
    if (storage == null || preOwner == null) return;
    try {
      final outcome = clearAllActiveInCache
          ? await storage.replaceLimitOrderSnapshot(
              environment: session.environment,
              expectedOwner: preOwner,
              rows: const [],
              skipIds: const {},
              guardUpdates: guardUpdates,
            )
          : await storage.upsertLimitOrders(
              environment: session.environment,
              expectedOwner: preOwner,
              rows: rows,
              guardUpdates: guardUpdates,
            );
      if (outcome == CacheWriteOutcome.committed) {
        if (clearAllActiveInCache && clearAllFloorSeq != null) {
          coordinator.markLimitSnapshotSynced(
            _scopeOf(session),
            clearAllFloorSeq,
          );
        }
        for (final MapEntry(key: id, value: seq) in seqById.entries) {
          coordinator.markPersisted(_entryKeyOf(session, id), seq);
        }
      }
    } on Exception {
      // Unpersisted overlays and guard mirrors remain active in coordinator.
    } on StateError {
      // Unpersisted overlays and guard mirrors remain active in coordinator.
    }
  }

  Future<Result<LimitOrderRate, ExchangeFailure>> getRate(
    String currencyCode,
  ) => _guard(
    'read the limit order rate',
    ExchangeLimitOrderProblem.load,
    (api) =>
        api.prices.getUserRate(fromCurrency: currencyCode, toCurrency: 'BTC'),
    _toRate,
  );

  Future<Result<LimitOrderRate, ExchangeFailure>> getSellRate(
    String currencyCode,
  ) => _guard(
    'read the sell rate',
    ExchangeLimitOrderProblem.load,
    (api) =>
        api.prices.getUserRate(fromCurrency: 'BTC', toCurrency: currencyCode),
    (rate) => _toRate(rate, currencyCode: currencyCode),
  );

  static LimitOrder _toLimitOrder(bbx.LimitOrder order) => LimitOrder(
    id: order.limitOrderId,
    number: order.limitOrderNumber ?? '',
    fiatAmount: double.parse(order.fiatAmount),
    currencyCode: order.currencyCode,
    limitPrice: double.parse(order.limitPrice),
    estimatedBtcAmount: double.parse(order.estimatedBtcAmount),
    status: limitOrderStatusFromWire(order.status),
    createdAt: DateTime.parse(order.createdAt),
    expiresAt: DateTime.parse(order.expiresAt),
    executedAt: switch (order.executedAt) {
      final timestamp? => DateTime.parse(timestamp),
      null => null,
    },
    cancelledAt: switch (order.cancelledAt) {
      final timestamp? => DateTime.parse(timestamp),
      null => null,
    },
    executedOrderId: order.executedOrderId,
    address: order.address ?? '',
  );

  static LimitOrderRate _toRate(bbx.UserRate rate, {String? currencyCode}) {
    currencyCode ??= rate.fromCurrency ?? '';
    final precision = rate.precision ?? 2;
    if (currencyCode.isEmpty) {
      throw const _UnreadableRate('no currency');
    }
    if (precision < 0) throw const _UnreadableRate('negative precision');
    final divisor = pow(10, precision);
    final indexPrice = rate.indexPrice / divisor;
    final userPrice = rate.userPrice / divisor;
    if (!indexPrice.isFinite || indexPrice <= 0) {
      throw const _UnreadableRate('index price not positive');
    }
    if (!userPrice.isFinite || userPrice <= 0) {
      throw const _UnreadableRate('user price not positive');
    }
    return LimitOrderRate(
      currencyCode: currencyCode,
      indexPrice: indexPrice,
      userPrice: userPrice,
    );
  }

  Future<CacheOwnerSnapshot?> _readOwner(CacheSessionKey session) async {
    final storage = _cacheStorage;
    if (storage == null) return null;
    try {
      final owner = await storage.readAuthoritativeOwner(session.environment);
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

  Future<bool> _sessionStillMatches() =>
      _isCurrentSession?.call() ?? Future.value(true);

  Future<Map<String, OrderGuardRecord>?> _safeReadGuardsNullable(
    CacheSessionKey session,
    CacheOwnerSnapshot owner,
  ) async {
    final storage = _cacheStorage;
    if (storage == null) return const {};
    try {
      return await storage.readGuards(
        environment: session.environment,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.limitOrdersScope,
      );
    } on Exception {
      return null;
    } on StateError {
      return null;
    }
  }

  Future<Map<String, OrderGuardRecord>> _safeReadGuards(
    CacheSessionKey session,
    CacheOwnerSnapshot owner,
  ) async => await _safeReadGuardsNullable(session, owner) ?? const {};

  Future<T?> _safeRun<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on Exception {
      return null;
    } on StateError {
      return null;
    }
  }

  static CacheScopeKey _scopeOf(CacheSessionKey session) => (
    environment: session.environment,
    epoch: session.epoch,
    fingerprint: session.fingerprint,
    scope: ExchangeOrderCacheStorage.limitOrdersScope,
  );

  static CacheEntryKey _entryKeyOf(CacheSessionKey session, String id) => (
    environment: session.environment,
    epoch: session.epoch,
    fingerprint: session.fingerprint,
    scope: ExchangeOrderCacheStorage.limitOrdersScope,
    id: id,
  );

  Future<Result<T, ExchangeFailure>> _guard<T, R>(
    String operation,
    ExchangeLimitOrderProblem fallback,
    Future<Result<R, bbx.BbxFailure>> Function(bbx.Bbx api) request,
    T Function(R value) read,
  ) async {
    try {
      return switch (await request(_api)) {
        Ok(:final value) => Ok(read(value)),
        Err(:final failure) => Err(_failure(failure, operation, fallback)),
      };
    } on Error {
      rethrow;
    } on _UnreadableRate catch (e, st) {
      log.severe(
        message: 'Unreadable reply to $operation',
        error: e.reason,
        trace: st,
      );
      return Err(ExchangeLimitOrderFailure(fallback, 'unreadable rate'));
    } catch (e, st) {
      final description = e.runtimeType.toString();
      log.severe(
        message: 'Failed to $operation',
        error: description,
        trace: st,
      );
      return Err(ExchangeUnexpectedFailure(description));
    }
  }

  ExchangeFailure _failure(
    bbx.BbxFailure failure,
    String operation,
    ExchangeLimitOrderProblem fallback,
  ) {
    switch (failure) {
      case bbx.BbxMissingCredentialFailure():
        return const ExchangeNotAuthenticatedFailure();
      case bbx.BbxCredentialUnavailableFailure():
        return ExchangeLimitOrderFailure(
          fallback,
          'Exchange credential unavailable',
        );
      case bbx.BbxFailure():
        break;
    }
    final description = '$failure';
    log.severe(
      message: 'Failed to $operation',
      error: description,
      trace: StackTrace.current,
    );
    return _mapFailure(failure, description, fallback);
  }

  static ExchangeFailure _mapFailure(
    bbx.BbxFailure failure,
    String description,
    ExchangeLimitOrderProblem fallback,
  ) => switch (failure) {
    bbx.BbxHttpFailure(status: 401) => ExchangeSessionRejectedFailure(
      description,
    ),
    bbx.BbxRpcFailure(apiCode: 'ERR_ORDTRG_LOMAX429') =>
      ExchangeLimitOrderFailure(
        ExchangeLimitOrderProblem.maximumActive,
        description,
      ),
    bbx.BbxRpcFailure(apiCode: 'ERR_ORDTRG_LO404') => ExchangeLimitOrderFailure(
      ExchangeLimitOrderProblem.notFound,
      description,
    ),
    bbx.BbxRpcFailure(apiCode: 'ERR_ORDTRG_ADDR400') =>
      ExchangeLimitOrderFailure(
        ExchangeLimitOrderProblem.invalidAddress,
        description,
      ),
    bbx.BbxHttpFailure() ||
    bbx.BbxRpcFailure() ||
    bbx.BbxResponseFormatFailure() => ExchangeLimitOrderFailure(
      fallback,
      description,
    ),
    _ => ExchangeUnexpectedFailure(description),
  };
}

final class _UnreadableRate implements Exception {
  final String reason;

  const _UnreadableRate(this.reason);
}
