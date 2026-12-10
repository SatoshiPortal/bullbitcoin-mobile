import 'dart:io';

import '../store_identity.dart';

import 'package:primitives/primitives.dart';
import 'package:meta/meta.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../domain/public_wallet_descriptor.dart';
import '../../domain/wallet_key.dart';
import '../../domain/wallet_revision.dart';

/// Bump whenever the pinned native SDK or native store layout changes.
/// Version 1: bull_sdk f4ee00bf61a810d034a397a41a2e40cd7903aa51, legacy BDK/LWK paths.
const writerSchemaVersion = 1;

/// SQL layout of the revision store. Unpublished layouts are not migrated.
const revisionStoreVersion = 2;

/// Intents contain no descriptors, addresses, endpoints or key material.
enum WriteIntent {
  create,
  load,
  broadcast,
  receive,
  sync,
  delete,
  repair,
  rebuild,
}

final class RevisionRecord {
  final WalletRevisionState state;
  final WriteIntent? intent;
  final int? candidate;
  final int? issued;
  final bool needsSync;
  final String? descriptorHash;
  final String? liquidCachePath;

  const RevisionRecord(
    this.state,
    this.intent,
    this.candidate,
    this.issued,
    this.needsSync,
    this.descriptorHash,
    this.liquidCachePath,
  );
}

/// Metadata is separate from both native stores and the never-deleted lock DB.
/// All mutations require the wallet lease. Transactions contain only synchronous
/// SQLite calls, never native IO or an await. Publication of committed states
/// belongs to [SqliteWalletRevisionReader]; this class only reads and writes rows.
final class RevisionStoreDatasource {
  static const _busyTimeoutMs = 5000;
  final Database _db;

  /// Local projection invalidations. They carry no candidate data.
  @internal
  void Function(WalletKey)? onPendingWrite;

  @internal
  void Function(WalletKey)? onWriteReleased;

  RevisionStoreDatasource._(this._db);

  /// Foreground only: creates the complete schema in one step in a blank file.
  /// A store at another version, or holding tables without a version, is
  /// refused with [RevisionStoreUnavailable].
  static RevisionStoreDatasource openForeground(String path) {
    File(path).parent.createSync(recursive: true);
    final db = sqlite3.open(path);
    try {
      _configure(db);
      if (db.userVersion == 0) {
        db.execute('BEGIN IMMEDIATE');
        try {
          if (db.userVersion == 0) {
            // Version 0 with tables is an unversioned develop layout, not a
            // blank file: refuse it so the caller quarantines it.
            if (db.select('SELECT 1 FROM sqlite_master LIMIT 1').isNotEmpty) {
              throw const RevisionStoreUnavailable();
            }
            db.execute(_schema);
            db.userVersion = revisionStoreVersion;
          }
          db.execute('COMMIT');
        } on Object {
          db.execute('ROLLBACK');
          rethrow;
        }
      }
      if (db.userVersion != revisionStoreVersion) {
        throw const RevisionStoreUnavailable();
      }
      return RevisionStoreDatasource._(db);
    } on Object {
      db.close();
      rethrow;
    }
  }

  /// Background and worker: opens the store only if it already exists at the
  /// current version, checked on the same connection. Never creates a file,
  /// a table or a migration.
  static RevisionStoreDatasource openExisting(String path) {
    Database? db;
    try {
      db = sqlite3.open(path, mode: OpenMode.readWrite);
      db.execute('PRAGMA busy_timeout = $_busyTimeoutMs');
      // Check before configuring: switching the journal mode writes the file.
      if (db.userVersion != revisionStoreVersion) {
        throw const RevisionStoreUnavailable();
      }
      _configure(db);
      return RevisionStoreDatasource._(db);
    } on SqliteException {
      db?.close();
      throw const RevisionStoreUnavailable();
    } on Object {
      db?.close();
      rethrow;
    }
  }

  static void _configure(Database db) {
    db.execute('PRAGMA busy_timeout = $_busyTimeoutMs');
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA synchronous = FULL');
  }

  static const _schema = '''CREATE TABLE revisions (
    wallet TEXT NOT NULL, network TEXT NOT NULL,
    generation INTEGER NOT NULL, revision INTEGER NOT NULL,
    lifecycle TEXT NOT NULL, intent TEXT, candidate INTEGER,
    issued INTEGER, needs_sync INTEGER NOT NULL DEFAULT 0,
    initialized_schema INTEGER NOT NULL DEFAULT 0,
    descriptor_hash TEXT, liquid_cache_path TEXT,
    sync_failed INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY(wallet, network));
    CREATE TABLE local_broadcasts (
    wallet TEXT NOT NULL, network TEXT NOT NULL,
    txid TEXT NOT NULL, broadcast_at INTEGER NOT NULL,
    persisted INTEGER NOT NULL DEFAULT 1,
    PRIMARY KEY(wallet, network, txid))''';

  static String _network(WalletKey key) => switch (key.network) {
    BitcoinNetwork() => 'bitcoin/${key.network.env.name}',
    LiquidNetwork() => 'liquid/${key.network.env.name}',
  };

  @internal
  RevisionRecord? record(WalletKey key) {
    final rows = _db.select(
      'SELECT * FROM revisions WHERE wallet = ? AND network = ?',
      [key.id, _network(key)],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    final intent = row['intent'] as String?;
    return RevisionRecord(
      WalletRevisionState(
        stamp: internalWalletRevision(
          key: key,
          generation: row['generation'] as int,
          revision: row['revision'] as int,
        ),
        lifecycle: WalletLifecycle.values.byName(row['lifecycle'] as String),
        initializedSchema: row['initialized_schema'] as int,
        issuedReceiveIndex: row['issued'] as int?,
        syncFailed: row['sync_failed'] == 1,
      ),
      intent == null ? null : WriteIntent.values.byName(intent),
      row['candidate'] as int?,
      row['issued'] as int?,
      row['needs_sync'] == 1,
      row['descriptor_hash'] as String?,
      row['liquid_cache_path'] as String?,
    );
  }

  /// The pending candidate is reserved durably before native reveal; it is not
  /// yet an issued address. A tombstone is durable before the first unlink.
  @internal
  void begin(WalletKey key, WriteIntent intent, {int? candidate}) {
    _reserveIntent(key, intent, candidate: candidate);
    onPendingWrite?.call(key);
  }

  /// Atomically reserves [WriteIntent.broadcast] and records [txid] as an
  /// unpersisted (`persisted = 0`) local broadcast before network relay.
  @internal
  void beginBroadcast(WalletKey key, String txid, int broadcastAtEpochSeconds) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      _reserveIntent(key, WriteIntent.broadcast);
      recordLocalBroadcast(
        key,
        txid,
        broadcastAtEpochSeconds,
        persisted: false,
      );
      _db.execute('COMMIT');
    } on Object {
      _db.execute('ROLLBACK');
      rethrow;
    }
    onPendingWrite?.call(key);
  }

  /// Reserves a sync intent while the caller still owns the wallet lease.
  /// Distinct wallets can contend on the shared revision database. Retry only
  /// a failed autocommit INSERT, before publishing or entering native apply.
  @internal
  Future<void> beginSync(WalletKey key) async {
    const window = Duration(seconds: 1);
    final watch = Stopwatch()..start();
    var delay = const Duration(milliseconds: 10);
    while (true) {
      try {
        _reserveIntent(key, WriteIntent.sync, nonBlocking: true);
        break;
      } on SqliteException catch (error) {
        final remaining = window - watch.elapsed;
        if (error.extendedResultCode != 5 ||
            error.causingStatement != _insertIntent ||
            !_db.autocommit ||
            remaining <= Duration.zero) {
          rethrow;
        }
        await Future<void>.delayed(delay < remaining ? delay : remaining);
        if (delay < const Duration(milliseconds: 80)) delay *= 2;
      }
    }
    onPendingWrite?.call(key);
  }

  static const _insertIntent = '''INSERT INTO revisions
      (wallet, network, generation, revision, lifecycle, intent, candidate,
       issued, needs_sync) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(wallet, network) DO UPDATE SET
       generation=excluded.generation, lifecycle=excluded.lifecycle,
       intent=excluded.intent, candidate=excluded.candidate''';

  void _reserveIntent(
    WalletKey key,
    WriteIntent intent, {
    int? candidate,
    bool nonBlocking = false,
  }) {
    final old = record(key);
    if (old?.intent != null && intent != WriteIntent.delete) {
      throw StateError('Unreconciled write');
    }
    final oldNumbers = old == null
        ? null
        : internalWalletRevisionNumbers(old.state.stamp);
    final oldGeneration = oldNumbers?.generation ?? 0;
    final generation =
        oldGeneration +
        (intent == WriteIntent.delete ||
                (intent == WriteIntent.create &&
                    (old == null ||
                        old.state.lifecycle == WalletLifecycle.deleted))
            ? 1
            : 0);
    final lifecycle = intent == WriteIntent.delete
        ? WalletLifecycle.deleted
        : WalletLifecycle.pendingWrite;
    final parameters = [
      key.id,
      _network(key),
      generation,
      oldNumbers?.revision ?? 0,
      lifecycle.name,
      intent.name,
      candidate,
      old?.issued,
      (old?.needsSync ?? false) ? 1 : 0,
    ];
    if (!nonBlocking) {
      _db.execute(_insertIntent, parameters);
      return;
    }
    // Bound this reservation with the Dart deadline rather than another
    // synchronous SQLite timeout on each retry. Restore before yielding.
    _db.execute('PRAGMA busy_timeout = 0');
    try {
      _db.execute(_insertIntent, parameters);
    } finally {
      _db.execute('PRAGMA busy_timeout = $_busyTimeoutMs');
    }
  }

  /// Candidate reservation belongs to the receive intent already covering
  /// native session construction (which itself may touch the store).
  @internal
  void reserveReceive(WalletKey key, int index) {
    if (record(key)?.intent != WriteIntent.receive) {
      throw StateError('No receive intent');
    }
    _db.execute(
      'UPDATE revisions SET candidate=? WHERE wallet=? AND network=?',
      [index, key.id, _network(key)],
    );
  }

  /// Escalates an interrupted sync to explicit repair without clearing its
  /// uncertainty or publishing a successful revision.
  @internal
  void requireRepair(WalletKey key) {
    _db.execute(
      "UPDATE revisions SET intent='repair', needs_sync=1 "
      'WHERE wallet=? AND network=?',
      [key.id, _network(key)],
    );
    onPendingWrite?.call(key);
  }

  /// Reserve reconstruction before creating a replacement store. Recovery must
  /// replay issued indices even when the new store already exists after a crash.
  /// [issued] can carry a reserved receive index into the rebuild high-water mark.
  @internal
  void requireRebuild(WalletKey key, {int? issued}) {
    _db.execute(
      "UPDATE revisions SET intent='rebuild', needs_sync=1, issued=COALESCE(?, issued) "
      'WHERE wallet=? AND network=?',
      [issued, key.id, _network(key)],
    );
    onPendingWrite?.call(key);
  }

  /// Clears a proven non-mutating attempt without invalidating snapshots.
  /// A successful no-op sync preserves health; a failed sync marks it stale.
  @internal
  WalletRevisionState? cancelUnchanged(
    WalletKey key,
    RevisionRecord? previous, {
    bool syncSucceeded = false,
  }) {
    final pending = record(key);
    final intent = pending?.intent;
    final unusedReceive =
        intent == WriteIntent.receive &&
        pending?.candidate == null &&
        previous != null &&
        previous.intent == null &&
        previous.candidate == null &&
        previous.state.lifecycle == WalletLifecycle.active &&
        previous.state.stamp == pending?.state.stamp;
    if (intent != WriteIntent.load &&
        intent != WriteIntent.broadcast &&
        intent != WriteIntent.sync &&
        !unusedReceive) {
      throw StateError('Only a non-mutating intent may be cancelled');
    }
    if (previous == null) {
      _db.execute('DELETE FROM revisions WHERE wallet=? AND network=?', [
        key.id,
        _network(key),
      ]);
    } else {
      _db.execute(
        'UPDATE revisions SET lifecycle=?, intent=NULL, candidate=NULL, sync_failed=? WHERE wallet=? AND network=?',
        [
          previous.state.lifecycle.name,
          (pending?.intent == WriteIntent.sync && !syncSucceeded) ||
                  previous.state.syncFailed
              ? 1
              : 0,
          key.id,
          _network(key),
        ],
      );
      return record(key)?.state;
    }
    return null;
  }

  /// Atomically removes an unpersisted (`persisted = 0`) local broadcast entry
  /// for [txid] and cancels [WriteIntent.broadcast] back to [previous].
  @internal
  WalletRevisionState? cancelBroadcast(
    WalletKey key,
    RevisionRecord? previous,
    String txid,
  ) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      _db.execute(
        'DELETE FROM local_broadcasts '
        'WHERE wallet = ? AND network = ? AND txid = ? AND persisted = 0',
        [key.id, _network(key), txid.toLowerCase()],
      );
      final state = cancelUnchanged(key, previous);
      _db.execute('COMMIT');
      return state;
    } on Object {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  @internal
  WalletRevisionState finish(
    WalletKey key, {
    int? issued,
    bool? needsSync,
    bool? syncFailed,
    PublicWalletDescriptor? initializedDescriptor,
    String? liquidCachePath,
  }) {
    _db.execute('BEGIN IMMEDIATE');
    late WalletRevisionState state;
    try {
      final old = record(key);
      if (old == null || old.intent == null) throw StateError('No intent');
      final deleted = old.intent == WriteIntent.delete;
      final creating = old.intent == WriteIntent.create;
      _db.execute(
        '''UPDATE revisions SET revision=revision+1,
        lifecycle=?, intent=NULL, candidate=NULL, issued=?, needs_sync=?, initialized_schema=?, descriptor_hash=?, liquid_cache_path=?, sync_failed=?
        WHERE wallet=? AND network=?''',
        [
          (deleted ? WalletLifecycle.deleted : WalletLifecycle.active).name,
          deleted ? null : (issued ?? (creating ? null : old.issued)),
          (needsSync ?? (creating ? false : old.needsSync)) ? 1 : 0,
          deleted
              ? 0
              : {
                  WriteIntent.create,
                  WriteIntent.load,
                  WriteIntent.broadcast,
                  WriteIntent.repair,
                  WriteIntent.rebuild,
                }.contains(old.intent)
              ? writerSchemaVersion
              : old.state.initializedSchema,
          deleted
              ? null
              : initializedDescriptor == null
              ? old.descriptorHash
              : descriptorDigest(initializedDescriptor),
          deleted
              ? null
              : initializedDescriptor == null
              ? old.liquidCachePath
              : liquidCachePath,
          (deleted || creating || needsSync == false
                  ? false
                  : syncFailed ?? old.state.syncFailed)
              ? 1
              : 0,
          key.id,
          _network(key),
        ],
      );
      final committed = record(key);
      if (committed == null) throw StateError('Missing revision');
      if (deleted) {
        _db.execute(
          'DELETE FROM local_broadcasts WHERE wallet=? AND network=?',
          [key.id, _network(key)],
        );
      }
      state = committed.state;
      _db.execute('COMMIT');
    } on Object {
      _db.execute('ROLLBACK');
      rethrow;
    }
    return state;
  }

  /// Atomically clears a pending broadcast intent, marks [key] as active and
  /// `needs_sync = 1`, and advances its revision so concurrent detached syncs
  /// refetch. Scoped to `intent = 'broadcast'` so it can never reactivate a
  /// deleted wallet.
  @internal
  void markNeedsSync(WalletKey key) {
    _db.execute(
      'UPDATE revisions SET lifecycle = ?, intent = NULL, candidate = NULL, '
      'needs_sync = 1, revision = revision + 1 '
      "WHERE wallet = ? AND network = ? AND intent = 'broadcast'",
      [WalletLifecycle.active.name, key.id, _network(key)],
    );
  }

  /// Records a locally accepted Bitcoin broadcast so immediate syncs within the
  /// grace window do not prematurely evict it before Electrum indexes it.
  @internal
  void recordLocalBroadcast(
    WalletKey key,
    String txid,
    int broadcastAtEpochSeconds, {
    bool persisted = true,
  }) {
    _db.execute(
      '''INSERT INTO local_broadcasts (wallet, network, txid, broadcast_at, persisted)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(wallet, network, txid) DO UPDATE SET
        broadcast_at = MAX(local_broadcasts.broadcast_at, excluded.broadcast_at),
        persisted = CASE
          WHEN excluded.persisted = 1 THEN 1
          ELSE local_broadcasts.persisted
        END''',
      [
        key.id,
        _network(key),
        txid.toLowerCase(),
        broadcastAtEpochSeconds,
        persisted ? 1 : 0,
      ],
    );
  }

  /// Removes a local broadcast protection (for example when replaced via RBF).
  @internal
  void removeLocalBroadcast(WalletKey key, String txid) {
    _db.execute(
      'DELETE FROM local_broadcasts WHERE wallet = ? AND network = ? AND txid = ?',
      [key.id, _network(key), txid.toLowerCase()],
    );
  }

  /// Returns locally broadcast txids still within the grace window.
  @internal
  Set<String> protectedLocalBroadcasts(
    WalletKey key, {
    required int cutoffEpochSeconds,
  }) {
    final rows = _db.select(
      'SELECT txid FROM local_broadcasts WHERE wallet = ? AND network = ? AND broadcast_at >= ?',
      [key.id, _network(key), cutoffEpochSeconds],
    );
    return {for (final row in rows) row['txid'] as String};
  }

  /// Prunes local broadcasts already observed in [observedTxids], displaced by
  /// [conflictTxids], or expired before [cutoffEpochSeconds]. Unpersisted
  /// (`persisted = 0`) broadcasts within the grace window are retained until
  /// observed, conflicted, or expired.
  @internal
  void pruneLocalBroadcasts(
    WalletKey key, {
    required Set<String> observedTxids,
    Set<String> conflictTxids = const {},
    required int cutoffEpochSeconds,
  }) {
    final normalized = {
      for (final txid in observedTxids) txid.toLowerCase(),
      for (final txid in conflictTxids) txid.toLowerCase(),
    };
    _db.execute('BEGIN IMMEDIATE');
    try {
      _db.execute(
        'DELETE FROM local_broadcasts WHERE wallet = ? AND network = ? AND broadcast_at < ?',
        [key.id, _network(key), cutoffEpochSeconds],
      );
      final remaining = _db.select(
        'SELECT txid FROM local_broadcasts WHERE wallet = ? AND network = ?',
        [key.id, _network(key)],
      );
      for (final row in remaining) {
        final txid = row['txid'] as String;
        if (normalized.contains(txid)) {
          _db.execute(
            'DELETE FROM local_broadcasts WHERE wallet = ? AND network = ? AND txid = ?',
            [key.id, _network(key), txid],
          );
        }
      }
      _db.execute('COMMIT');
    } on Object {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Prunes settled or expired unpersisted (`persisted = 0`) local broadcasts
  /// and returns whether any unsettled unpersisted broadcast remains within
  /// the grace window (requiring `needsSync` to stay `true`).
  @internal
  bool hasUnsettledUnpersistedBroadcasts(
    WalletKey key, {
    required Set<String> observedTxids,
    required Set<String> conflictTxids,
    required int cutoffEpochSeconds,
  }) {
    final settled = {
      for (final txid in observedTxids) txid.toLowerCase(),
      for (final txid in conflictTxids) txid.toLowerCase(),
    };
    _db.execute('BEGIN IMMEDIATE');
    try {
      _db.execute(
        'DELETE FROM local_broadcasts '
        'WHERE wallet = ? AND network = ? AND persisted = 0 AND broadcast_at <= ?',
        [key.id, _network(key), cutoffEpochSeconds],
      );
      final remaining = _db.select(
        'SELECT txid FROM local_broadcasts WHERE wallet = ? AND network = ? AND persisted = 0',
        [key.id, _network(key)],
      );
      var unsettled = false;
      for (final row in remaining) {
        final txid = row['txid'] as String;
        if (settled.contains(txid)) {
          _db.execute(
            'DELETE FROM local_broadcasts WHERE wallet = ? AND network = ? AND txid = ?',
            [key.id, _network(key), txid],
          );
        } else {
          unsettled = true;
        }
      }
      _db.execute('COMMIT');
      return unsettled;
    } on Object {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void close() => _db.close();
}

/// Missing, or at a version this build neither creates nor migrates.
final class RevisionStoreUnavailable implements Exception {
  const RevisionStoreUnavailable();
}
