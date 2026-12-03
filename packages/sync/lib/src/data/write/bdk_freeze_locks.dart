import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:sqlite3/sqlite3.dart';

/// Keeps a BDK store's locked outpoints aligned with the user freezes.
///
/// A freeze is committed to the labels store, which is the durable source of
/// truth, and must also stop this wallet's own coin selection. The two SQLite
/// databases cannot share a transaction, so [claimsTable] records which locks
/// this app created: a claim is written before its lock, and removed only
/// after the unlock is persisted. Every call is therefore replayable, and an
/// interruption leaves the coin locked rather than spendable.
///
/// Locks owned by another user of the store are never claimed or released.
final class BdkFreezeLocks {
  static const claimsTable = 'bull_user_freeze_locks';

  /// Locks every outpoint of [frozen] that this wallet holds and returns the
  /// outpoints this app claims in the store afterwards, so callers exclude
  /// them from selection.
  ///
  /// Never unlocks: an outpoint leaves the frozen set only through [release],
  /// so a labels store that loses a freeze cannot silently unfreeze a coin
  /// here. Throws when the lock state could not be persisted; the claims stay
  /// recorded for the next replay.
  static Set<Outpoint> apply(
    bdk.Wallet wallet,
    String path,
    Set<Outpoint> frozen, {
    required bool Function() persist,
  }) {
    final database = sqlite3.open(path);
    try {
      database.execute('PRAGMA busy_timeout = 2000');
      final managed = _claims(database);
      final locked = {
        for (final point in wallet.listLockedOutpoints()) _outpoint(point),
      };
      final held = {
        for (final output in wallet.listOutput()) _outpoint(output.outpoint),
      };
      // A freeze is global, so a wallet locks the outpoints it holds; other
      // wallets lock the same outpoint from their own store.
      final desired = {
        for (final point in frozen)
          if (held.contains(point)) point,
      };
      final acquire = desired.difference(locked);
      // Every recorded claim stays excluded, even when its label is gone: a
      // missing label never unfreezes a coin here.
      if (acquire.isEmpty) return managed;
      _ensureClaims(database);
      for (final point in acquire) {
        // The durable claim precedes the native write, so a crash never
        // leaves a lock this app cannot recognise as its own.
        database.execute(
          'INSERT OR IGNORE INTO $claimsTable (txid, vout) VALUES (?, ?)',
          [point.txId, point.vout],
        );
        wallet.lockOutpoint(outpoint: _native(point));
      }
      if (!persist()) {
        throw const FreezeLockUnconfirmed();
      }
      return {...managed, ...acquire};
    } finally {
      database.close();
    }
  }

  /// Unlocks [outpoints] this app claimed, then forgets the claims.
  ///
  /// Only an explicit unfreeze reaches this: reconcile never releases a lock.
  /// Throws when the unlock could not be persisted; the claims then stay
  /// recorded and the next unfreeze replays the release.
  static void release(
    bdk.Wallet wallet,
    String path,
    Set<Outpoint> outpoints, {
    required bool Function() persist,
  }) {
    if (outpoints.isEmpty) return;
    final database = sqlite3.open(path);
    try {
      database.execute('PRAGMA busy_timeout = 2000');
      final targets = _claims(database).intersection(outpoints);
      if (targets.isEmpty) return;
      final locked = {
        for (final point in wallet.listLockedOutpoints()) _outpoint(point),
      };
      final unlock = targets.intersection(locked);
      for (final point in unlock) {
        wallet.unlockOutpoint(outpoint: _native(point));
      }
      if (unlock.isNotEmpty && !persist()) {
        throw const FreezeLockUnconfirmed();
      }
      for (final point in targets) {
        database.execute(
          'DELETE FROM $claimsTable WHERE txid = ? AND vout = ?',
          [point.txId, point.vout],
        );
      }
    } finally {
      database.close();
    }
  }

  static Set<Outpoint> _claims(Database database) {
    final exists = database.select(
      "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = ?",
      [claimsTable],
    );
    if (exists.isEmpty) return const {};
    return {
      for (final row in database.select('SELECT txid, vout FROM $claimsTable'))
        (txId: row['txid'] as String, vout: row['vout'] as int),
    };
  }

  static void _ensureClaims(Database database) {
    database.execute(
      'CREATE TABLE IF NOT EXISTS $claimsTable ('
      'txid TEXT NOT NULL, vout INTEGER NOT NULL, '
      'PRIMARY KEY (txid, vout))',
    );
  }

  static Outpoint _outpoint(bdk.OutPoint point) =>
      (txId: point.txid.toString(), vout: point.vout);

  static bdk.OutPoint _native(Outpoint point) => bdk.OutPoint(
    txid: bdk.Txid.fromString(hex: point.txId),
    vout: point.vout,
  );
}

/// Thrown when BDK did not confirm a staged lock change.
///
/// It is an [Exception] on purpose: a write command maps it to a typed storage
/// failure, so the spend is refused instead of crashing the writer.
final class FreezeLockUnconfirmed implements Exception {
  const FreezeLockUnconfirmed();

  @override
  String toString() => 'BDK did not persist the wallet lock change';
}
