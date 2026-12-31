import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:synchronized/synchronized.dart';

import '../domain/entities/limit_order.dart';
import '../domain/entities/order.dart';
import '../domain/exchange_environment.dart';
import '../domain/exchange_failure.dart';
import 'order_cache_codec.dart';
import 'order_status_wire.dart';
import 'storage/exchange_order_cache_storage.dart';

typedef CacheSessionKey = ({
  ExchangeEnvironment environment,
  int epoch,
  String fingerprint,
});

typedef CacheScopeKey = ({
  ExchangeEnvironment environment,
  int epoch,
  String fingerprint,
  String scope,
});

typedef CacheEntryKey = ({
  ExchangeEnvironment environment,
  int epoch,
  String fingerprint,
  String scope,
  String id,
});

typedef ConfirmedOverlayEntry<T> = ({
  int seq,
  T entity,
  int rank,
  bool persisted,
});

/// Session-scoped in-memory concurrency coordinator, monotonic overlay store,
/// per-scope FIFO mutation locks, and two-slot single-flight sync scheduler.
///
/// Lives inside `Exchange._open` and is NEVER persisted to SQLite (resets
/// cleanly on restart while `exchange_order_guards` remains durable).
final class ExchangeOrderCacheCoordinator {
  int _mutationSeq = 0;

  final Map<CacheEntryKey, int> _minWriteSeq = {};
  final Map<CacheScopeKey, int> _scopeFloorSeq = {};
  final Map<CacheEntryKey, ConfirmedOverlayEntry<Object>> _confirmedOverlay =
      {};
  final Map<CacheEntryKey, OrderGuardRecord> _guardMirror = {};
  final Map<CacheScopeKey, Lock> _mutationLocks = {};
  final List<int> _activeReadStartSeqs = [];
  final Map<CacheScopeKey, _TwoSlotFlight<List<Order>>> _orderSyncFlights = {};
  final Map<CacheScopeKey, _OrderSyncProgress> _orderSyncProgress = {};
  final Map<CacheScopeKey, _PeriodicFlight> _periodicOrderFlights = {};
  final Set<CacheScopeKey> _limitSnapshotInvalidatedScopes = {};

  int get currentMutationSeq => _mutationSeq;

  /// Clears all in-memory state for sessions other than [active], or all state
  /// when [active] is null (sign-out / expiry / session switch).
  void retainOnlySession(CacheSessionKey? active) {
    bool keep(ExchangeEnvironment env, int epoch, String fingerprint) =>
        active != null &&
        active.environment == env &&
        active.epoch == epoch &&
        active.fingerprint == fingerprint;

    _minWriteSeq.removeWhere(
      (k, _) => !keep(k.environment, k.epoch, k.fingerprint),
    );
    _scopeFloorSeq.removeWhere(
      (k, _) => !keep(k.environment, k.epoch, k.fingerprint),
    );
    _confirmedOverlay.removeWhere(
      (k, _) => !keep(k.environment, k.epoch, k.fingerprint),
    );
    _guardMirror.removeWhere(
      (k, _) => !keep(k.environment, k.epoch, k.fingerprint),
    );
    _mutationLocks.removeWhere(
      (k, _) => !keep(k.environment, k.epoch, k.fingerprint),
    );
    _orderSyncFlights.removeWhere(
      (k, _) => !keep(k.environment, k.epoch, k.fingerprint),
    );
    for (final scope in _orderSyncProgress.keys.toList()) {
      if (!keep(scope.environment, scope.epoch, scope.fingerprint)) {
        clearOrderSyncProgress(scope, invalidate: true);
      }
    }
    _periodicOrderFlights.removeWhere(
      (k, _) => !keep(k.environment, k.epoch, k.fingerprint),
    );
    _limitSnapshotInvalidatedScopes.removeWhere(
      (k) => !keep(k.environment, k.epoch, k.fingerprint),
    );
  }

  /// Runs a mutation serialized per `(environment, epoch, fingerprint, scope)`.
  Future<T> runMutation<T>(CacheScopeKey scope, Future<T> Function() action) {
    final lock = _mutationLocks.putIfAbsent(scope, Lock.new);
    return lock.synchronized(action);
  }

  /// Registers a read start sequence before issuing a network RPC and runs
  /// [action], removing the start sequence and replaying deferred pruning of
  /// `persisted: true` overlays in `finally`.
  Future<T> runRead<T>(Future<T> Function(int startSeq) action) async {
    final startSeq = _mutationSeq;
    _activeReadStartSeqs.add(startSeq);
    try {
      return await action(startSeq);
    } finally {
      _activeReadStartSeqs.remove(startSeq);
      _prunePersistedOverlays();
    }
  }

  /// Two-slot single-flight scheduler for regular order history sync, keyed by
  /// `(environment, epoch, fingerprint)`. A caller arriving while a sync is
  /// already in flight awaits a follow-up sync started after its arrival.
  Future<Result<List<Order>, ExchangeFailure>> runOrderSyncFlight(
    CacheScopeKey scope,
    Future<Result<List<Order>, ExchangeFailure>> Function() sync,
  ) {
    final flight = _orderSyncFlights.putIfAbsent(
      scope,
      _TwoSlotFlight<List<Order>>.new,
    );
    return flight.run(() async {
      try {
        return await sync();
      } finally {
        clearOrderSyncProgress(scope);
      }
    });
  }

  void publishOrderSyncProgress(CacheScopeKey scope, List<Order> orders) {
    final progress = _orderSyncProgress.putIfAbsent(
      scope,
      _OrderSyncProgress.new,
    );
    final snapshot = List<Order>.unmodifiable(orders);
    progress.latest = snapshot;
    progress.controller.add(snapshot);
  }

  Stream<List<Order>> subscribeOrderSyncProgress(CacheScopeKey scope) =>
      Stream.multi((listener) {
        final progress = _orderSyncProgress.putIfAbsent(
          scope,
          _OrderSyncProgress.new,
        );
        final subscription = progress.controller.stream.listen(
          listener.add,
          onDone: listener.close,
        );
        if (progress.latest case final latest?) listener.add(latest);
        listener.onCancel = () async {
          await subscription.cancel();
          if (identical(_orderSyncProgress[scope], progress) &&
              progress.latest == null &&
              !progress.controller.hasListener) {
            clearOrderSyncProgress(scope);
          }
        };
      });

  void clearOrderSyncProgress(CacheScopeKey scope, {bool invalidate = false}) {
    final progress = _orderSyncProgress[scope];
    if (progress == null) return;
    progress.latest = null;
    // A queued watcher may still need progress from a follow-up cold flight.
    if (invalidate || !progress.controller.hasListener) {
      _orderSyncProgress.remove(scope);
      unawaited(progress.controller.close());
    }
  }

  /// Called under the scope mutation lock after a foreground cache write.
  /// Only a running periodic scan needs to remember these observations.
  void recordForegroundOrderWrites(CacheScopeKey scope, Iterable<String> ids) {
    _periodicOrderFlights[scope]?.foregroundWriteIds?.addAll(ids);
  }

  Set<String> foregroundOrderWritesDuringReconcile(CacheScopeKey scope) =>
      _periodicOrderFlights[scope]?.foregroundWriteIds ?? const {};

  void recordForegroundOrderReconciliation(CacheScopeKey scope) {
    if (_periodicOrderFlights[scope] case final periodic?) {
      periodic.foregroundReconciled = true;
    }
  }

  bool hasForegroundOrderReconciliation(CacheScopeKey scope) =>
      _periodicOrderFlights[scope]?.foregroundReconciled ?? false;

  /// Start when the foreground queue first empties. Subsequent reads do not
  /// invalidate the scan. Session invalidation removes the token immediately
  /// so a new schedule never waits for an obsolete request to drain.
  void schedulePeriodicOrderReconcile(
    CacheScopeKey scope,
    Future<void> Function(bool Function()) reconcile,
  ) {
    if (_periodicOrderFlights.containsKey(scope)) return;
    final periodic = _PeriodicFlight();
    _periodicOrderFlights[scope] = periodic;
    bool stillCurrent() => identical(_periodicOrderFlights[scope], periodic);
    unawaited(
      Future<void>(() async {
        try {
          while (stillCurrent()) {
            final idle = _orderSyncFlights[scope]?.idle;
            if (idle == null) break;
            await idle;
          }
          if (!stillCurrent()) return;
          periodic.foregroundWriteIds = {};
          await reconcile(stillCurrent);
        } finally {
          if (identical(_periodicOrderFlights[scope], periodic)) {
            _periodicOrderFlights.remove(scope);
          }
        }
      }),
    );
  }

  /// Records a confirmed mutation BEFORE attempting best-effort SQLite
  /// write-through, returning the assigned sequence number.
  int recordConfirmedMutation({
    required CacheEntryKey key,
    required Object entity,
    required int rank,
    OrderGuardRecord? guard,
    bool bumpScopeFloor = false,
  }) {
    final seq = ++_mutationSeq;
    _minWriteSeq[key] = seq;
    _confirmedOverlay[key] = (
      seq: seq,
      entity: entity,
      rank: rank,
      persisted: false,
    );
    if (guard != null) {
      _upsertGuardMirror(key, guard);
    }
    if (bumpScopeFloor) {
      _scopeFloorSeq[_scopeOf(key)] = seq;
    }
    return seq;
  }

  /// Bumps the scope-level floor sequence (used by `cancelAll()`), invalidating
  /// older reads, pre-floor active display overlays, and cached SQLite active
  /// limit-order snapshots until SQLite replacement succeeds.
  int bumpScopeFloor(CacheScopeKey scope) {
    final seq = ++_mutationSeq;
    _scopeFloorSeq[scope] = seq;
    _limitSnapshotInvalidatedScopes.add(scope);
    final terminalLimitRank = limitOrderStatusRank(LimitOrderStatus.cancelled);
    _confirmedOverlay.removeWhere(
      (key, entry) =>
          _matchesScope(key, scope) &&
          entry.seq < seq &&
          entry.entity is LimitOrder &&
          entry.rank < terminalLimitRank,
    );
    return seq;
  }

  /// Clears in-memory active-snapshot invalidation once a SQLite replacement
  /// for [scope] at or after the current floor succeeds.
  void markLimitSnapshotSynced(CacheScopeKey scope, int seq) {
    if (seq >= (_scopeFloorSeq[scope] ?? 0)) {
      _limitSnapshotInvalidatedScopes.remove(scope);
    }
  }

  /// Whether pre-floor SQLite active limit-order rows for [scope] must be
  /// hidden because a `cancelAll()` succeeded without a confirmed SQLite wipe.
  bool isLimitSnapshotInvalidated(CacheScopeKey scope) =>
      _limitSnapshotInvalidatedScopes.contains(scope);

  /// Marks an overlay entry as `persisted: true` after SQLite write-through
  /// succeeds and prunes it immediately if no older read is in flight.
  void markPersisted(CacheEntryKey key, int seq) {
    final current = _confirmedOverlay[key];
    if (current != null && current.seq == seq) {
      _confirmedOverlay[key] = (
        seq: current.seq,
        entity: current.entity,
        rank: current.rank,
        persisted: true,
      );
      _prunePersistedOverlays();
    }
  }

  /// Records a guard in the in-memory session mirror (respecting terminal
  /// monotonicity and monotonic `referenceDeadlineMs`).
  void mirrorGuard(CacheEntryKey key, OrderGuardRecord guard) =>
      _upsertGuardMirror(key, guard);

  /// Removes a `'pending_create'` guard from the in-memory mirror (called on
  /// explicit `ERR_ORDTRG_LO404` / `ExchangeLimitOrderProblem.notFound`).
  void removePendingCreateMirror(CacheEntryKey key) {
    final existing = _guardMirror[key];
    if (existing?.kind == OrderGuardKind.pendingCreate) {
      _guardMirror.remove(key);
    }
  }

  /// Lifts a renewable [OrderStatus.expired] guard in the in-memory mirror when
  /// [newDeadlineMs] strictly exceeds its reference deadline.
  void liftExpiredMirror(CacheEntryKey key, int newDeadlineMs) {
    final existing = _guardMirror[key];
    if (existing == null) return;
    final ref = existing.referenceDeadlineMs;
    if (existing.kind == OrderGuardKind.terminal &&
        existing.statusValue == OrderStatus.expired.value &&
        ref != null &&
        newDeadlineMs > ref) {
      _guardMirror.remove(key);
    }
  }

  /// Lifts an expired guard in the in-memory mirror after the exchange answered
  /// a refresh with the order open again: either expired status, since the
  /// refresh itself renews the order. A cancelled or completed order stays
  /// guarded, and a [OrderStatus.expired] guard still needs a later
  /// [newDeadlineMs] than its reference.
  void liftExpiredMirrorOnRefresh(CacheEntryKey key, int? newDeadlineMs) {
    final existing = _guardMirror[key];
    if (existing == null || existing.kind != OrderGuardKind.terminal) return;
    switch (orderStatusFromWire(existing.statusValue)) {
      case OrderStatus.orderExpired:
        _guardMirror.remove(key);
      case OrderStatus.expired when newDeadlineMs != null:
        liftExpiredMirror(key, newDeadlineMs);
      case _:
        return;
    }
  }

  /// Whether a confirmed mutation for [key] was recorded strictly after
  /// [startSeq].
  bool isNewerWrite(CacheEntryKey key, int startSeq) =>
      (_minWriteSeq[key] ?? 0) > startSeq;

  /// Whether any scope-level mutation or write was recorded strictly after
  /// [startSeq].
  bool hasScopeMutationSince(CacheScopeKey scope, int startSeq) =>
      isScopeBlocked(scope, startSeq) ||
      newerWriteIds(scope, startSeq).isNotEmpty;

  /// Returns whether a snapshot replacement started at [startSeq] is blocked by
  /// a scope-level floor (e.g. `cancelAll()`).
  bool isScopeBlocked(CacheScopeKey scope, int startSeq) =>
      (_scopeFloorSeq[scope] ?? 0) > startSeq;

  /// Returns all IDs in [scope] whose `_minWriteSeq > startSeq`.
  Set<String> newerWriteIds(CacheScopeKey scope, int startSeq) => {
    for (final MapEntry(:key, :value) in _minWriteSeq.entries)
      if (_matchesScope(key, scope) && value > startSeq) key.id,
  };

  /// Returns merged guards for [scope] combining durable SQLite guards and the
  /// in-memory session mirror (mirror wins when SQLite write failed).
  Map<String, OrderGuardRecord> mergedGuards(
    CacheScopeKey scope,
    Map<String, OrderGuardRecord> persistedGuards,
  ) {
    final merged = Map<String, OrderGuardRecord>.from(persistedGuards);
    for (final MapEntry(:key, :value) in _guardMirror.entries) {
      if (!_matchesScope(key, scope)) continue;
      final existing = merged[key.id];
      merged[key.id] = _mergeGuard(scope.scope, existing, value);
    }
    return merged;
  }

  /// Returns all unpersisted (`persisted: false`) overlays for [scope].
  Map<String, ConfirmedOverlayEntry<T>> unpersistedOverlays<T>(
    CacheScopeKey scope,
  ) => {
    for (final MapEntry(:key, :value) in _confirmedOverlay.entries)
      if (_matchesScope(key, scope) && !value.persisted && value.entity is T)
        key.id: (
          seq: value.seq,
          entity: value.entity as T,
          rank: value.rank,
          persisted: false,
        ),
  };

  /// Returns all overlays (both persisted and unpersisted) for [scope].
  Map<String, ConfirmedOverlayEntry<T>> allOverlays<T>(CacheScopeKey scope) => {
    for (final MapEntry(:key, :value) in _confirmedOverlay.entries)
      if (_matchesScope(key, scope) && value.entity is T)
        key.id: (
          seq: value.seq,
          entity: value.entity as T,
          rank: value.rank,
          persisted: value.persisted,
        ),
  };

  /// Whether a live regular order with [incomingDeadlineMs] observed at
  /// [startSeq] legitimately supersedes a renewable `OrderStatus.expired`
  /// overlay for [key].
  bool isRenewableExpiredOverlaySuperseded(
    CacheEntryKey key, {
    required int startSeq,
    required int? incomingDeadlineMs,
  }) {
    final entry = _confirmedOverlay[key];
    if (entry == null || startSeq < entry.seq) return false;
    final entity = entry.entity;
    if (entity is! Order ||
        !isRenewableExpiredOrderStatus(entity.orderStatus)) {
      return false;
    }
    final existingDeadlineMs = entity.confirmationDeadline
        ?.toUtc()
        .millisecondsSinceEpoch;
    return existingDeadlineMs != null &&
        incomingDeadlineMs != null &&
        incomingDeadlineMs > existingDeadlineMs;
  }

  /// Removes an unpersisted overlay once a live response with
  /// `liveRank >= overlay.rank` (or a proven renewable-expiry renewal) and
  /// `startSeq >= overlay.seq` has persisted.
  void clearSupersededUnpersistedOverlay(
    CacheEntryKey key, {
    required int startSeq,
    required int liveRank,
    int? incomingDeadlineMs,
  }) {
    final entry = _confirmedOverlay[key];
    if (entry != null &&
        !entry.persisted &&
        startSeq >= entry.seq &&
        (liveRank >= entry.rank ||
            isRenewableExpiredOverlaySuperseded(
              key,
              startSeq: startSeq,
              incomingDeadlineMs: incomingDeadlineMs,
            ))) {
      _confirmedOverlay.remove(key);
    }
  }

  /// Removes a non-terminal limit-order overlay when an exhaustive live
  /// `listActiveAuthorized()` started after `overlay.seq` omits the ID and it is not
  /// protected by a `'pending_create'` guard.
  void clearAbsentNonTerminalLimitOverlay(
    CacheEntryKey key, {
    required int startSeq,
  }) {
    final entry = _confirmedOverlay[key];
    if (entry != null &&
        startSeq >= entry.seq &&
        entry.rank < limitOrderStatusRank(LimitOrderStatus.cancelled)) {
      _confirmedOverlay.remove(key);
    }
  }

  /// Applies passive display overlays to a regular-order list.
  List<Order> applyOrderDisplayOverlays({
    required CacheScopeKey scope,
    required List<Order> orders,
    required Map<String, OrderGuardRecord> guards,
    int? startSeq,
  }) {
    final byId = <String, Order>{for (final o in orders) o.orderId: o};
    final overlays = startSeq == null
        ? unpersistedOverlays<Order>(scope)
        : allOverlays<Order>(scope);

    for (final MapEntry(key: id, value: overlay) in overlays.entries) {
      final live = byId[id];
      final liveRank = live == null
          ? absentLifecycleRank
          : orderStatusRank(live.orderStatus);
      final guard = guards[id];
      final guardTerminal = guard?.kind == OrderGuardKind.terminal;
      final overlayDeadlineMs = overlay.entity.confirmationDeadline
          ?.toUtc()
          .millisecondsSinceEpoch;
      final liveDeadlineMs = live?.confirmationDeadline
          ?.toUtc()
          .millisecondsSinceEpoch;
      final renewableSuperseded =
          live != null &&
          startSeq != null &&
          startSeq >= overlay.seq &&
          isRenewableExpiredOrderStatus(overlay.entity.orderStatus) &&
          !live.orderStatus.isTerminal &&
          overlayDeadlineMs != null &&
          liveDeadlineMs != null &&
          liveDeadlineMs > overlayDeadlineMs;
      final overlayIsNewerRenewal =
          live != null &&
          (startSeq == null || overlay.seq > startSeq) &&
          isRenewableExpiredOrderStatus(live.orderStatus) &&
          !overlay.entity.orderStatus.isTerminal &&
          overlayDeadlineMs != null &&
          liveDeadlineMs != null &&
          overlayDeadlineMs > liveDeadlineMs;

      final useOverlay = renewableSuperseded
          ? false
          : overlayIsNewerRenewal
          ? true
          : startSeq == null
          ? overlay.rank >= liveRank
          : overlay.seq > startSeq
          ? liveRank <= overlay.rank
          : liveRank < overlay.rank ||
                (guardTerminal &&
                    liveRank < orderStatusRank(OrderStatus.completed));
      if (useOverlay) {
        byId[id] = overlay.entity;
      }
    }

    final result = byId.values.toList()
      ..sort((a, b) {
        final byTime = b.createdAt.compareTo(a.createdAt);
        if (byTime != 0) return byTime;
        return b.orderId.compareTo(a.orderId);
      });
    return result;
  }

  /// Applies passive display overlays and terminal guards to active limit
  /// orders, re-filtering `isOpen`.
  List<LimitOrder> applyLimitOrderDisplayOverlays({
    required CacheScopeKey scope,
    required List<LimitOrder> orders,
    required Map<String, OrderGuardRecord> guards,
    int? startSeq,
  }) {
    final byId = <String, LimitOrder>{for (final o in orders) o.id: o};
    final overlays = startSeq == null
        ? unpersistedOverlays<LimitOrder>(scope)
        : allOverlays<LimitOrder>(scope);

    for (final MapEntry(key: id, value: overlay) in overlays.entries) {
      final live = byId[id];
      final liveRank = live == null
          ? absentLifecycleRank
          : limitOrderStatusRank(live.status);
      final useOverlay = startSeq == null
          ? overlay.rank >= liveRank
          : overlay.seq > startSeq
          ? liveRank <= overlay.rank
          : liveRank < overlay.rank;
      if (useOverlay) {
        byId[id] = overlay.entity;
      }
    }

    // Suppress any ID with a confirmed terminal guard from the open list.
    byId.removeWhere((id, order) {
      if (!order.isOpen) return true;
      return guards[id]?.kind == OrderGuardKind.terminal;
    });

    final result = byId.values.toList()
      ..sort((a, b) {
        final byTime = b.createdAt.compareTo(a.createdAt);
        if (byTime != 0) return byTime;
        return b.id.compareTo(a.id);
      });
    return result;
  }

  /// A contradictory detail reply cannot override a terminal observation
  /// made in this session, even if a new deadline would lift a durable guard.
  bool contradictsOrderMirror(
    CacheEntryKey key,
    OrderStatus liveStatus, {
    required bool isTerminal,
  }) {
    final guard = _guardMirror[key];
    if (guard == null || guard.kind != OrderGuardKind.terminal) return false;
    return !isTerminal ||
        (isRenewableExpiredOrderStatus(liveStatus) &&
            isPermanentTerminalOrderStatus(
              orderStatusFromWire(guard.statusValue),
            ));
  }

  bool contradictsLimitOrderMirror(CacheEntryKey key, LimitOrder liveOrder) =>
      liveOrder.isOpen && _guardMirror[key]?.kind == OrderGuardKind.terminal;

  /// Passive history reads require proof of renewal to lift a terminal guard.
  bool contradictsOrderGuard({
    required CacheEntryKey key,
    required Order liveOrder,
    required OrderGuardRecord? guard,
    required int startSeq,
  }) {
    if (guard == null || guard.kind != OrderGuardKind.terminal) return false;
    final guardStatus = orderStatusFromWire(guard.statusValue);
    final liveStatus = liveOrder.orderStatus;
    if (orderStatusRank(liveStatus) >= orderStatusRank(OrderStatus.completed)) {
      return isPermanentTerminalOrderStatus(guardStatus) &&
          isRenewableExpiredOrderStatus(liveStatus);
    }
    if (!isRenewableExpiredOrderStatus(guardStatus)) return true;
    if (isNewerWrite(key, startSeq)) return true;
    final ref = guard.referenceDeadlineMs;
    final incoming = liveOrder.confirmationDeadline
        ?.toUtc()
        .millisecondsSinceEpoch;
    return ref == null || incoming == null || incoming <= ref;
  }

  void _prunePersistedOverlays() {
    if (_activeReadStartSeqs.isEmpty) {
      _confirmedOverlay.removeWhere((_, entry) => entry.persisted);
      return;
    }
    var minActive = _activeReadStartSeqs.first;
    for (final seq in _activeReadStartSeqs) {
      if (seq < minActive) minActive = seq;
    }
    _confirmedOverlay.removeWhere(
      (_, entry) => entry.persisted && entry.seq <= minActive,
    );
  }

  void _upsertGuardMirror(CacheEntryKey key, OrderGuardRecord incoming) {
    final existing = _guardMirror[key];
    _guardMirror[key] = _mergeGuard(key.scope, existing, incoming);
  }

  static OrderGuardRecord _mergeGuard(
    String scope,
    OrderGuardRecord? existing,
    OrderGuardRecord incoming,
  ) {
    if (existing == null) return incoming;
    if (existing.kind == OrderGuardKind.terminal &&
        incoming.kind == OrderGuardKind.pendingCreate) {
      return existing;
    }
    final existingRenewable =
        scope == ExchangeOrderCacheStorage.ordersScope &&
        existing.statusValue == OrderStatus.expired.value;
    final incomingRenewable =
        scope == ExchangeOrderCacheStorage.ordersScope &&
        incoming.statusValue == OrderStatus.expired.value;
    if (existing.kind == OrderGuardKind.terminal &&
        !existingRenewable &&
        incomingRenewable) {
      return existing;
    }
    if (existing.kind == OrderGuardKind.terminal &&
        incoming.kind == OrderGuardKind.terminal &&
        existingRenewable &&
        incomingRenewable) {
      final a = existing.referenceDeadlineMs;
      final b = incoming.referenceDeadlineMs;
      final maxDeadline = (a != null && b != null)
          ? (a >= b ? a : b)
          : (a ?? b);
      return (
        itemId: incoming.itemId,
        kind: OrderGuardKind.terminal,
        statusValue: incoming.statusValue,
        referenceDeadlineMs: maxDeadline,
      );
    }
    return incoming;
  }

  static CacheScopeKey _scopeOf(CacheEntryKey key) => (
    environment: key.environment,
    epoch: key.epoch,
    fingerprint: key.fingerprint,
    scope: key.scope,
  );

  static bool _matchesScope(CacheEntryKey key, CacheScopeKey scope) =>
      key.environment == scope.environment &&
      key.epoch == scope.epoch &&
      key.fingerprint == scope.fingerprint &&
      key.scope == scope.scope;
}

final class _TwoSlotFlight<T> {
  Future<Result<T, ExchangeFailure>>? _active;
  Completer<Result<T, ExchangeFailure>>? _queued;
  Completer<void>? _idle;

  Future<void>? get idle => _idle?.future;

  Future<Result<T, ExchangeFailure>> run(
    Future<Result<T, ExchangeFailure>> Function() work,
  ) {
    if (_active == null) {
      _idle ??= Completer<void>();
      Future<Result<T, ExchangeFailure>> execute() async {
        try {
          return await Future.sync(work);
        } finally {
          _active = null;
          final next = _queued;
          if (next != null) {
            _queued = null;
            unawaited(
              run(work).then(next.complete, onError: next.completeError),
            );
          } else {
            _idle?.complete();
            _idle = null;
          }
        }
      }

      final future = execute();
      _active = future;
      return future;
    }
    final queued = _queued ??= Completer<Result<T, ExchangeFailure>>();
    return queued.future;
  }
}

final class _PeriodicFlight {
  Set<String>? foregroundWriteIds;
  bool foregroundReconciled = false;
}

final class _OrderSyncProgress {
  final controller = StreamController<List<Order>>.broadcast();
  List<Order>? latest;
}
