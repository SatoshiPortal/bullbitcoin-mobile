import 'package:drift/drift.dart' show Variable;

import '../../domain/entities/order.dart' show OrderStatus;
import '../../domain/exchange_environment.dart';
import 'exchange_account_fingerprint.dart';
import 'exchange_database.dart';
import 'exchange_store.dart';

/// Current schema version for serialized order and limit-order cache payloads.
const exchangeOrderCachePayloadVersion = 1;

typedef CacheOwnerSnapshot = ({String fingerprint, int generation});

typedef CachedOrderRow = ({
  String orderId,
  int createdAtMs,
  String orderType,
  bool isTerminal,
  bool fromListSync,
  int payloadVersion,
  String? bitcoinTxId,
  String? liquidTxId,
  String? payjoinTxId,
  String payloadJson,
  int updatedAtMs,
  String? statusValue,
  int? confirmationDeadlineMs,
});

typedef CachedLimitOrderRow = ({
  String limitOrderId,
  int createdAtMs,
  bool isOpen,
  int payloadVersion,
  String payloadJson,
  int updatedAtMs,
});

typedef OrderSyncStateSnapshot = ({
  bool backfillComplete,
  bool reconcileRequired,
  bool hadRejectedRows,
  int payloadVersion,
  int? lastSyncedAtMs,
  int? lastFullReconcileAtMs,
});

enum OrderGuardKind {
  terminal('terminal'),
  pendingCreate('pending_create');

  final String wire;
  const OrderGuardKind(this.wire);

  static OrderGuardKind? fromWire(String raw) => switch (raw) {
    'terminal' => OrderGuardKind.terminal,
    'pending_create' => OrderGuardKind.pendingCreate,
    _ => null,
  };
}

typedef OrderGuardRecord = ({
  String itemId,
  OrderGuardKind kind,
  String statusValue,
  int? referenceDeadlineMs,
});

enum CacheWriteOutcome {
  committed,
  correctedTerminalGuard,
  ownerMismatch,
  refusedByGuard,
}

/// Internal Drift-backed storage for the Exchange order cache and durable
/// owner-scoped guards, sharing the single admitted [ExchangeStore].
final class ExchangeOrderCacheStorage {
  static const ordersScope = 'orders';
  static const limitOrdersScope = 'limit_orders';

  final ExchangeStore _store;

  const ExchangeOrderCacheStorage(this._store);

  ExchangeDatabase get _db => _store.database;

  /// Reads the authoritative owner for [environment] inside a transaction,
  /// deriving and seeding `account_fingerprint` from `exchange_api_credentials`
  /// if it is still null (e.g. immediately after legacy import).
  Future<CacheOwnerSnapshot?> readAuthoritativeOwner(
    ExchangeEnvironment environment,
  ) => _db.transaction(() => _readAuthoritativeOwnerInTx(_env(environment)));

  Future<
    ({
      List<CachedOrderRow> rows,
      OrderSyncStateSnapshot? syncState,
      Map<String, OrderGuardRecord> guards,
    })?
  >
  readOrdersSnapshot({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) return null;
      final orderRows = await _db
          .customSelect(
            'SELECT order_id, created_at_ms, order_type, is_terminal, '
            'from_list_sync, payload_version, bitcoin_tx_id, liquid_tx_id, '
            'payjoin_tx_id, payload_json, updated_at_ms '
            'FROM exchange_order_cache '
            'WHERE environment = ? '
            'ORDER BY created_at_ms DESC, order_id DESC',
            variables: [Variable<String>(env)],
          )
          .get();
      final syncState = await _readSyncStateInTx(env);
      final guards = await _readGuardsInTx(env, ordersScope);
      return (
        rows: [
          for (final r in orderRows)
            (
              orderId: r.read<String>('order_id'),
              createdAtMs: r.read<int>('created_at_ms'),
              orderType: r.read<String>('order_type'),
              isTerminal: r.read<int>('is_terminal') != 0,
              fromListSync: r.read<int>('from_list_sync') != 0,
              payloadVersion: r.read<int>('payload_version'),
              bitcoinTxId: r.readNullable<String>('bitcoin_tx_id'),
              liquidTxId: r.readNullable<String>('liquid_tx_id'),
              payjoinTxId: r.readNullable<String>('payjoin_tx_id'),
              payloadJson: r.read<String>('payload_json'),
              updatedAtMs: r.read<int>('updated_at_ms'),
              statusValue: null,
              confirmationDeadlineMs: null,
            ),
        ],
        syncState: syncState,
        guards: guards,
      );
    });
  }

  Future<OrderSyncStateSnapshot?> readSyncState({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) return null;
      return _readSyncStateInTx(env);
    });
  }

  Future<Set<String>?> readListSyncedOrderIds({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    required Iterable<String> candidateIds,
  }) {
    final ids = candidateIds.toSet().toList();
    if (ids.isEmpty) return Future.value(const <String>{});
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) return null;
      final placeholders = List.filled(ids.length, '?').join(', ');
      final rows = await _db
          .customSelect(
            'SELECT order_id FROM exchange_order_cache '
            'WHERE environment = ? AND from_list_sync = 1 '
            'AND order_id IN ($placeholders)',
            variables: [
              Variable<String>(env),
              for (final id in ids) Variable<String>(id),
            ],
          )
          .get();
      return {for (final r in rows) r.read<String>('order_id')};
    });
  }

  Future<List<String>?> readOpenOrderIds({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) return null;
      final rows = await _db
          .customSelect(
            'SELECT c.order_id FROM exchange_order_cache c '
            'WHERE c.environment = ? AND c.is_terminal = 0 '
            'AND NOT EXISTS ('
            '  SELECT 1 FROM exchange_order_guards g '
            '  WHERE g.environment = c.environment '
            '    AND g.scope = ? '
            '    AND g.item_id = c.order_id '
            "    AND g.guard_kind = 'terminal'"
            ')',
            variables: [Variable<String>(env), Variable<String>(ordersScope)],
          )
          .get();
      return [for (final r in rows) r.read<String>('order_id')];
    });
  }

  Future<CacheWriteOutcome> markReconcileRequired({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    bool hadRejectedRows = false,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) {
        return CacheWriteOutcome.ownerMismatch;
      }
      final existing = await _readSyncStateInTx(env);
      await _db.customStatement(
        'INSERT INTO exchange_order_sync_state '
        '(environment, backfill_complete, reconcile_required, '
        'had_rejected_rows, payload_version, last_synced_at_ms, '
        'last_full_reconcile_at_ms) '
        'VALUES (?, ?, 1, ?, ?, ?, ?) '
        'ON CONFLICT(environment) DO UPDATE SET '
        'reconcile_required = 1, '
        'had_rejected_rows = MAX(had_rejected_rows, excluded.had_rejected_rows)',
        [
          env,
          (existing?.backfillComplete ?? false) ? 1 : 0,
          (hadRejectedRows || (existing?.hadRejectedRows ?? false)) ? 1 : 0,
          existing?.payloadVersion ?? exchangeOrderCachePayloadVersion,
          existing?.lastSyncedAtMs,
          existing?.lastFullReconcileAtMs,
        ],
      );
      return CacheWriteOutcome.committed;
    });
  }

  Future<CacheWriteOutcome> commitIncrementalHead({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    required List<CachedOrderRow> rows,
    required bool anyRejected,
    required int syncedAtMs,
    required Set<String> skipIds,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) {
        return CacheWriteOutcome.ownerMismatch;
      }
      final guards = await _readGuardsInTx(env, ordersScope);
      for (final row in rows) {
        if (skipIds.contains(row.orderId)) continue;
        await _ingestOrderRowInTx(env, row, guards, promoteFromListSync: true);
      }
      final existing = await _readSyncStateInTx(env);
      // Rejections here are diagnostic only. A malformed entry can be
      // permanent; re-arm reconciliation only on an explicit escalation.
      await _db.customStatement(
        'INSERT INTO exchange_order_sync_state '
        '(environment, backfill_complete, reconcile_required, '
        'had_rejected_rows, payload_version, last_synced_at_ms, '
        'last_full_reconcile_at_ms) '
        'VALUES (?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(environment) DO UPDATE SET '
        'had_rejected_rows = MAX(had_rejected_rows, excluded.had_rejected_rows), '
        'last_synced_at_ms = excluded.last_synced_at_ms',
        [
          env,
          (existing?.backfillComplete ?? false) ? 1 : 0,
          (existing?.reconcileRequired ?? false) ? 1 : 0,
          (anyRejected || (existing?.hadRejectedRows ?? false)) ? 1 : 0,
          existing?.payloadVersion ?? exchangeOrderCachePayloadVersion,
          syncedAtMs,
          existing?.lastFullReconcileAtMs,
        ],
      );
      return CacheWriteOutcome.committed;
    });
  }

  Future<CacheWriteOutcome> upsertColdBackfillPage({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    required List<CachedOrderRow> rows,
    required Set<String> skipIds,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) {
        return CacheWriteOutcome.ownerMismatch;
      }
      final guards = await _readGuardsInTx(env, ordersScope);
      for (final row in rows) {
        if (skipIds.contains(row.orderId)) continue;
        await _ingestOrderRowInTx(env, row, guards, promoteFromListSync: false);
      }
      return CacheWriteOutcome.committed;
    });
  }

  Future<CacheWriteOutcome> commitFullReconciliation({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    required List<CachedOrderRow> rows,
    required Set<String> scannedIds,
    required Set<String> skipIds,
    required bool anyRejected,
    required int reconciledAtMs,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) {
        return CacheWriteOutcome.ownerMismatch;
      }
      final guards = await _readGuardsInTx(env, ordersScope);
      for (final row in rows) {
        if (skipIds.contains(row.orderId)) continue;
        await _ingestOrderRowInTx(env, row, guards, promoteFromListSync: true);
      }
      if (!anyRejected) {
        final existingRows = await _db
            .customSelect(
              'SELECT order_id FROM exchange_order_cache WHERE environment = ?',
              variables: [Variable<String>(env)],
            )
            .get();
        for (final existing in existingRows) {
          final id = existing.read<String>('order_id');
          if (!scannedIds.contains(id) && !skipIds.contains(id)) {
            await _db.customUpdate(
              'DELETE FROM exchange_order_cache '
              'WHERE environment = ? AND order_id = ?',
              variables: [Variable<String>(env), Variable<String>(id)],
            );
          }
        }
      }
      await _db.customStatement(
        'INSERT INTO exchange_order_sync_state '
        '(environment, backfill_complete, reconcile_required, '
        'had_rejected_rows, payload_version, last_synced_at_ms, '
        'last_full_reconcile_at_ms) '
        'VALUES (?, 1, 0, ?, ?, ?, ?) '
        'ON CONFLICT(environment) DO UPDATE SET '
        'backfill_complete = 1, '
        'reconcile_required = 0, '
        'had_rejected_rows = excluded.had_rejected_rows, '
        'payload_version = excluded.payload_version, '
        'last_synced_at_ms = excluded.last_synced_at_ms, '
        'last_full_reconcile_at_ms = excluded.last_full_reconcile_at_ms',
        [
          env,
          anyRejected ? 1 : 0,
          exchangeOrderCachePayloadVersion,
          reconciledAtMs,
          reconciledAtMs,
        ],
      );
      return CacheWriteOutcome.committed;
    });
  }

  /// Writes one order. Only an authoritative detail read may supply
  /// [canCorrectTerminalGuard], rechecking its session-local guard and sequence
  /// under the mutation lock when this transaction finds a contradiction.
  Future<CacheWriteOutcome> upsertSingleOrder({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    required CachedOrderRow row,
    OrderGuardRecord? guard,
    bool Function()? canCorrectTerminalGuard,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) {
        return CacheWriteOutcome.ownerMismatch;
      }
      final guards = await _readGuardsInTx(env, ordersScope);
      final existing = guards[row.orderId];
      final incomingStatus = row.statusValue ?? guard?.statusValue;
      final correctGuard =
          canCorrectTerminalGuard != null &&
          existing != null &&
          existing.kind == OrderGuardKind.terminal &&
          (!row.isTerminal ||
              (incomingStatus != null &&
                  _isRenewableOrderGuard(ordersScope, incomingStatus) &&
                  !_isRenewableOrderGuard(ordersScope, existing.statusValue)));
      if (correctGuard) {
        if (!canCorrectTerminalGuard()) return CacheWriteOutcome.refusedByGuard;
        await _deleteGuardInTx(env, ordersScope, row.orderId);
        guards.remove(row.orderId);
      }
      final written = await _ingestOrderRowInTx(
        env,
        row,
        guards,
        promoteFromListSync: false,
        explicitGuard: guard,
      );
      if (!written) return CacheWriteOutcome.refusedByGuard;
      return correctGuard
          ? CacheWriteOutcome.correctedTerminalGuard
          : CacheWriteOutcome.committed;
    });
  }

  Future<
    ({List<CachedLimitOrderRow> rows, Map<String, OrderGuardRecord> guards})?
  >
  readCachedActiveLimitOrders({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) return null;
      final rows = await _db
          .customSelect(
            'SELECT limit_order_id, created_at_ms, is_open, payload_version, '
            'payload_json, updated_at_ms '
            'FROM exchange_limit_order_cache '
            'WHERE environment = ? AND is_open = 1 '
            'ORDER BY created_at_ms DESC, limit_order_id DESC',
            variables: [Variable<String>(env)],
          )
          .get();
      final guards = await _readGuardsInTx(env, limitOrdersScope);
      return (
        rows: [
          for (final r in rows)
            (
              limitOrderId: r.read<String>('limit_order_id'),
              createdAtMs: r.read<int>('created_at_ms'),
              isOpen: r.read<int>('is_open') != 0,
              payloadVersion: r.read<int>('payload_version'),
              payloadJson: r.read<String>('payload_json'),
              updatedAtMs: r.read<int>('updated_at_ms'),
            ),
        ],
        guards: guards,
      );
    });
  }

  Future<CacheWriteOutcome> replaceLimitOrderSnapshot({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    required List<CachedLimitOrderRow> rows,
    required Set<String> skipIds,
    required List<OrderGuardRecord> guardUpdates,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) {
        return CacheWriteOutcome.ownerMismatch;
      }
      final guards = await _readGuardsInTx(env, limitOrdersScope);
      for (final guard in guardUpdates) {
        final refused = await _upsertGuardInTx(
          env,
          limitOrdersScope,
          guard,
          guards[guard.itemId],
        );
        if (!refused) guards[guard.itemId] = guard;
      }
      final existingRows = await _db
          .customSelect(
            'SELECT limit_order_id FROM exchange_limit_order_cache '
            'WHERE environment = ?',
            variables: [Variable<String>(env)],
          )
          .get();
      final incomingIds = {for (final r in rows) r.limitOrderId};
      for (final existing in existingRows) {
        final id = existing.read<String>('limit_order_id');
        if (!incomingIds.contains(id) && !skipIds.contains(id)) {
          await _db.customUpdate(
            'DELETE FROM exchange_limit_order_cache '
            'WHERE environment = ? AND limit_order_id = ?',
            variables: [Variable<String>(env), Variable<String>(id)],
          );
        }
      }
      for (final row in rows) {
        if (skipIds.contains(row.limitOrderId)) continue;
        if (_blockedByTerminalGuard(guards[row.limitOrderId], !row.isOpen)) {
          continue;
        }
        await _upsertLimitOrderRowInTx(env, row);
      }
      return CacheWriteOutcome.committed;
    });
  }

  Future<CacheWriteOutcome> upsertLimitOrders({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    required List<CachedLimitOrderRow> rows,
    required List<OrderGuardRecord> guardUpdates,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) {
        return CacheWriteOutcome.ownerMismatch;
      }
      final guards = await _readGuardsInTx(env, limitOrdersScope);
      for (final guard in guardUpdates) {
        final refused = await _upsertGuardInTx(
          env,
          limitOrdersScope,
          guard,
          guards[guard.itemId],
        );
        if (!refused) guards[guard.itemId] = guard;
      }
      for (final row in rows) {
        if (_blockedByTerminalGuard(guards[row.limitOrderId], !row.isOpen)) {
          continue;
        }
        await _upsertLimitOrderRowInTx(env, row);
      }
      return CacheWriteOutcome.committed;
    });
  }

  /// Writes an authoritative detail reply, correcting any superseded durable
  /// terminal guard in the same transaction as its replacement row.
  Future<CacheWriteOutcome> upsertLiveLimitOrder({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    required CachedLimitOrderRow row,
    required OrderGuardRecord? guard,
    required bool Function() canCorrectTerminalGuard,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) {
        return CacheWriteOutcome.ownerMismatch;
      }
      final existing = (await _readGuardsInTx(
        env,
        limitOrdersScope,
      ))[row.limitOrderId];
      final correctGuard =
          row.isOpen && existing?.kind == OrderGuardKind.terminal;
      if (correctGuard) {
        if (!canCorrectTerminalGuard()) return CacheWriteOutcome.refusedByGuard;
        await _deleteGuardInTx(env, limitOrdersScope, row.limitOrderId);
      }
      if (guard != null) {
        await _upsertGuardInTx(env, limitOrdersScope, guard, existing);
      }
      await _upsertLimitOrderRowInTx(env, row);
      return correctGuard
          ? CacheWriteOutcome.correctedTerminalGuard
          : CacheWriteOutcome.committed;
    });
  }

  Future<Map<String, OrderGuardRecord>?> readGuards({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    required String scope,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) return null;
      return _readGuardsInTx(env, scope);
    });
  }

  Future<CacheWriteOutcome> upsertGuard({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    required String scope,
    required OrderGuardRecord guard,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) {
        return CacheWriteOutcome.ownerMismatch;
      }
      final existing = (await _readGuardsInTx(env, scope))[guard.itemId];
      final refused = await _upsertGuardInTx(env, scope, guard, existing);
      return refused
          ? CacheWriteOutcome.refusedByGuard
          : CacheWriteOutcome.committed;
    });
  }

  /// Lifts a renewable [OrderStatus.expired] guard only when
  /// [referenceDeadlineMs] is present and [newDeadlineMs] is strictly greater.
  Future<({CacheWriteOutcome outcome, bool lifted})> liftExpiredOrderGuard({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    required String orderId,
    required int newDeadlineMs,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) {
        return (outcome: CacheWriteOutcome.ownerMismatch, lifted: false);
      }
      final existing = (await _readGuardsInTx(env, ordersScope))[orderId];
      if (existing == null) {
        return (outcome: CacheWriteOutcome.committed, lifted: false);
      }
      final ref = existing.referenceDeadlineMs;
      if (existing.kind != OrderGuardKind.terminal ||
          existing.statusValue != OrderStatus.expired.value ||
          ref == null ||
          newDeadlineMs <= ref) {
        return (outcome: CacheWriteOutcome.committed, lifted: false);
      }
      await _db.customUpdate(
        'DELETE FROM exchange_order_guards '
        'WHERE environment = ? AND scope = ? AND item_id = ?',
        variables: [
          Variable<String>(env),
          const Variable<String>(ordersScope),
          Variable<String>(orderId),
        ],
      );
      return (outcome: CacheWriteOutcome.committed, lifted: true);
    });
  }

  /// Removes a `'pending_create'` guard (only called on explicit
  /// `ERR_ORDTRG_LO404` / `ExchangeLimitOrderProblem.notFound`).
  Future<CacheWriteOutcome> deletePendingCreateGuard({
    required ExchangeEnvironment environment,
    required CacheOwnerSnapshot expectedOwner,
    required String limitOrderId,
  }) {
    final env = _env(environment);
    return _db.transaction(() async {
      if (!await _ownerMatchesInTx(env, expectedOwner)) {
        return CacheWriteOutcome.ownerMismatch;
      }
      await _db.customUpdate(
        'DELETE FROM exchange_order_guards '
        "WHERE environment = ? AND scope = ? AND item_id = ? "
        "AND guard_kind = 'pending_create'",
        variables: [
          Variable<String>(env),
          const Variable<String>(limitOrdersScope),
          Variable<String>(limitOrderId),
        ],
      );
      return CacheWriteOutcome.committed;
    });
  }

  Future<CacheOwnerSnapshot?> _readAuthoritativeOwnerInTx(String env) async {
    final ownerRow = await _db
        .customSelect(
          'SELECT owner_generation, account_fingerprint '
          'FROM exchange_cache_owner WHERE environment = ?',
          variables: [Variable<String>(env)],
        )
        .getSingleOrNull();
    if (ownerRow == null) return null;
    final generation = ownerRow.read<int>('owner_generation');
    var fingerprint = ownerRow.readNullable<String>('account_fingerprint');
    if (fingerprint == null) {
      final credRow = await _db
          .customSelect(
            'SELECT encoded_record FROM exchange_api_credentials '
            'WHERE environment = ?',
            variables: [Variable<String>(env)],
          )
          .getSingleOrNull();
      final derived = fingerprintOfCredentialRecord(
        credRow?.readNullable<String>('encoded_record'),
      );
      if (derived == null) return null;
      await _db.customUpdate(
        'UPDATE exchange_cache_owner SET account_fingerprint = ? '
        'WHERE environment = ?',
        variables: [Variable<String>(derived), Variable<String>(env)],
      );
      fingerprint = derived;
    }
    return (fingerprint: fingerprint, generation: generation);
  }

  Future<bool> _ownerMatchesInTx(
    String env,
    CacheOwnerSnapshot expected,
  ) async {
    final current = await _readAuthoritativeOwnerInTx(env);
    return current != null &&
        current.fingerprint == expected.fingerprint &&
        current.generation == expected.generation;
  }

  Future<OrderSyncStateSnapshot?> _readSyncStateInTx(String env) async {
    final row = await _db
        .customSelect(
          'SELECT backfill_complete, reconcile_required, had_rejected_rows, '
          'payload_version, last_synced_at_ms, last_full_reconcile_at_ms '
          'FROM exchange_order_sync_state WHERE environment = ?',
          variables: [Variable<String>(env)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    return (
      backfillComplete: row.read<int>('backfill_complete') != 0,
      reconcileRequired: row.read<int>('reconcile_required') != 0,
      hadRejectedRows: row.read<int>('had_rejected_rows') != 0,
      payloadVersion: row.read<int>('payload_version'),
      lastSyncedAtMs: row.readNullable<int>('last_synced_at_ms'),
      lastFullReconcileAtMs: row.readNullable<int>('last_full_reconcile_at_ms'),
    );
  }

  Future<Map<String, OrderGuardRecord>> _readGuardsInTx(
    String env,
    String scope,
  ) async {
    final rows = await _db
        .customSelect(
          'SELECT item_id, guard_kind, status_value, reference_deadline_ms '
          'FROM exchange_order_guards WHERE environment = ? AND scope = ?',
          variables: [Variable<String>(env), Variable<String>(scope)],
        )
        .get();
    final result = <String, OrderGuardRecord>{};
    for (final row in rows) {
      final kind = OrderGuardKind.fromWire(row.read<String>('guard_kind'));
      if (kind == null) continue;
      final itemId = row.read<String>('item_id');
      result[itemId] = (
        itemId: itemId,
        kind: kind,
        statusValue: row.read<String>('status_value'),
        referenceDeadlineMs: row.readNullable<int>('reference_deadline_ms'),
      );
    }
    return result;
  }

  /// Centralized transactional lifecycle validation + atomic guard/row update
  /// for regular orders across list ingestion, backfill, and single-order paths.
  /// Returns `true` if the row was written, or `false` if refused by a guard.
  Future<bool> _ingestOrderRowInTx(
    String env,
    CachedOrderRow row,
    Map<String, OrderGuardRecord> guards, {
    required bool promoteFromListSync,
    OrderGuardRecord? explicitGuard,
  }) async {
    final existingGuard = guards[row.orderId];
    final incomingStatus = row.statusValue ?? explicitGuard?.statusValue;
    final incomingIsRenewableExpired =
        incomingStatus != null &&
        _isRenewableOrderGuard(ordersScope, incomingStatus);

    if (existingGuard != null &&
        existingGuard.kind == OrderGuardKind.terminal) {
      final existingIsRenewable = _isRenewableOrderGuard(
        ordersScope,
        existingGuard.statusValue,
      );
      if (!existingIsRenewable) {
        // Permanent terminal guard: reject non-terminal and permanent ->
        // renewable expired regressions.
        if (!row.isTerminal || incomingIsRenewableExpired) {
          return false;
        }
      } else if (!row.isTerminal) {
        // Renewable expired guard: allow lift only with strictly newer deadline.
        final ref = existingGuard.referenceDeadlineMs;
        final incomingDeadline = row.confirmationDeadlineMs;
        if (ref == null ||
            incomingDeadline == null ||
            incomingDeadline <= ref) {
          return false;
        }
        await _deleteGuardInTx(env, ordersScope, row.orderId);
        guards.remove(row.orderId);
      }
    }

    final guardToPersist =
        explicitGuard ??
        (row.isTerminal && incomingStatus != null
            ? (
                itemId: row.orderId,
                kind: OrderGuardKind.terminal,
                statusValue: incomingStatus,
                referenceDeadlineMs: incomingIsRenewableExpired
                    ? row.confirmationDeadlineMs
                    : null,
              )
            : null);
    if (guardToPersist != null) {
      final currentGuard = guards[guardToPersist.itemId];
      final refused = await _upsertGuardInTx(
        env,
        ordersScope,
        guardToPersist,
        currentGuard,
      );
      if (refused) return false;
      guards[guardToPersist.itemId] = guardToPersist;
    }

    await _upsertOrderRowInTx(
      env,
      row,
      promoteFromListSync: promoteFromListSync,
    );
    return true;
  }

  Future<void> _deleteGuardInTx(String env, String scope, String id) async {
    await _db.customUpdate(
      'DELETE FROM exchange_order_guards '
      'WHERE environment = ? AND scope = ? AND item_id = ?',
      variables: [
        Variable<String>(env),
        Variable<String>(scope),
        Variable<String>(id),
      ],
    );
  }

  /// Returns `true` when the incoming guard was refused due to a monotonic
  /// regression (e.g. permanent terminal -> renewable expired, or terminal ->
  /// pending_create).
  Future<bool> _upsertGuardInTx(
    String env,
    String scope,
    OrderGuardRecord incoming,
    OrderGuardRecord? existing,
  ) async {
    if (existing != null) {
      // Never downgrade a terminal guard to pending_create.
      if (existing.kind == OrderGuardKind.terminal &&
          incoming.kind == OrderGuardKind.pendingCreate) {
        return true;
      }
      // Never downgrade a permanent terminal tombstone to renewable expired.
      if (existing.kind == OrderGuardKind.terminal &&
          !_isRenewableOrderGuard(scope, existing.statusValue) &&
          _isRenewableOrderGuard(scope, incoming.statusValue)) {
        return true;
      }
    }

    // Never persist a renewable expired tombstone without a reference deadline.
    if (incoming.kind == OrderGuardKind.terminal &&
        _isRenewableOrderGuard(scope, incoming.statusValue) &&
        incoming.referenceDeadlineMs == null) {
      return false;
    }

    // Monotonic reference_deadline_ms on expired -> expired (explicit NULL handling).
    int? nextDeadlineMs = incoming.referenceDeadlineMs;
    if (existing != null &&
        existing.kind == OrderGuardKind.terminal &&
        incoming.kind == OrderGuardKind.terminal &&
        _isRenewableOrderGuard(scope, existing.statusValue) &&
        _isRenewableOrderGuard(scope, incoming.statusValue)) {
      final existingRef = existing.referenceDeadlineMs;
      if (existingRef != null &&
          (nextDeadlineMs == null || nextDeadlineMs < existingRef)) {
        nextDeadlineMs = existingRef;
      }
    }

    await _db.customStatement(
      'INSERT INTO exchange_order_guards '
      '(environment, scope, item_id, guard_kind, status_value, reference_deadline_ms) '
      'VALUES (?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(environment, scope, item_id) DO UPDATE SET '
      'guard_kind = excluded.guard_kind, '
      'status_value = excluded.status_value, '
      'reference_deadline_ms = excluded.reference_deadline_ms',
      [
        env,
        scope,
        incoming.itemId,
        incoming.kind.wire,
        incoming.statusValue,
        nextDeadlineMs,
      ],
    );
    return false;
  }

  Future<void> _upsertOrderRowInTx(
    String env,
    CachedOrderRow row, {
    required bool promoteFromListSync,
  }) async {
    await _db.customStatement(
      'INSERT INTO exchange_order_cache '
      '(environment, order_id, created_at_ms, order_type, is_terminal, '
      'from_list_sync, payload_version, bitcoin_tx_id, liquid_tx_id, '
      'payjoin_tx_id, payload_json, updated_at_ms) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(environment, order_id) DO UPDATE SET '
      'created_at_ms = excluded.created_at_ms, '
      'order_type = excluded.order_type, '
      'is_terminal = excluded.is_terminal, '
      'from_list_sync = MAX(from_list_sync, excluded.from_list_sync), '
      'payload_version = excluded.payload_version, '
      'bitcoin_tx_id = excluded.bitcoin_tx_id, '
      'liquid_tx_id = excluded.liquid_tx_id, '
      'payjoin_tx_id = excluded.payjoin_tx_id, '
      'payload_json = excluded.payload_json, '
      'updated_at_ms = excluded.updated_at_ms',
      [
        env,
        row.orderId,
        row.createdAtMs,
        row.orderType,
        row.isTerminal ? 1 : 0,
        promoteFromListSync ? 1 : (row.fromListSync ? 1 : 0),
        row.payloadVersion,
        row.bitcoinTxId,
        row.liquidTxId,
        row.payjoinTxId,
        row.payloadJson,
        row.updatedAtMs,
      ],
    );
  }

  Future<void> _upsertLimitOrderRowInTx(
    String env,
    CachedLimitOrderRow row,
  ) async {
    await _db.customStatement(
      'INSERT INTO exchange_limit_order_cache '
      '(environment, limit_order_id, created_at_ms, is_open, payload_version, '
      'payload_json, updated_at_ms) '
      'VALUES (?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(environment, limit_order_id) DO UPDATE SET '
      'created_at_ms = excluded.created_at_ms, '
      'is_open = excluded.is_open, '
      'payload_version = excluded.payload_version, '
      'payload_json = excluded.payload_json, '
      'updated_at_ms = excluded.updated_at_ms',
      [
        env,
        row.limitOrderId,
        row.createdAtMs,
        row.isOpen ? 1 : 0,
        row.payloadVersion,
        row.payloadJson,
        row.updatedAtMs,
      ],
    );
  }

  static bool _blockedByTerminalGuard(
    OrderGuardRecord? guard,
    bool incomingIsTerminal,
  ) =>
      guard != null &&
      guard.kind == OrderGuardKind.terminal &&
      !incomingIsTerminal;

  static bool _isRenewableOrderGuard(String scope, String statusValue) =>
      scope == ordersScope && statusValue == OrderStatus.expired.value;

  static String _env(ExchangeEnvironment environment) => environment.name;
}
