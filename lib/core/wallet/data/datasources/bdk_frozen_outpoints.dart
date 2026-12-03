import 'dart:io';

import 'package:bb_mobile/core/wallet/data/datasources/bdk_facade.dart';
import 'package:bb_mobile/core/wallet/data/datasources/wallet_metadata_datasource.dart';
import 'package:bb_mobile/core/wallet/data/models/wallet_metadata_model.dart';
import 'package:bb_mobile/core/wallet/data/models/wallet_model.dart';
import 'package:bull_sdk/bdk.dart' as bdk;
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';

typedef WalletFreezeRow = ({String walletId, String txId, int vout});

class BdkFrozenOutpoints {
  final WalletMetadataDatasource _metadata;

  BdkFrozenOutpoints(this._metadata);

  Future<void> reconcile(List<WalletFreezeRow> rows, {String? walletId}) async {
    final wallets = walletId == null
        ? await _metadata.fetchAll()
        : [?await _metadata.fetch(walletId)];
    final frozen = {for (final row in rows) (txId: row.txId, vout: row.vout)};
    for (final metadata in wallets) {
      if (!metadata.isBitcoin) continue;
      final model = WalletModel.fromMetadata(metadata);
      final path = await BdkFacade.walletDatabasePath(model.hexId);
      final exists = await File(path).exists();
      final attributed = {
        for (final row in rows)
          if (row.walletId == model.id) (txId: row.txId, vout: row.vout),
      };
      // Only a known owner needs a new database. Unattributed imports are replayed after wallet sync.
      if (!exists) {
        if (attributed.isEmpty) continue;
        final created = await BdkFacade.createPublicWallet(
          model,
          recreateOnError: false,
        );
        created.dispose();
      }
      final journal = sqlite3.open(path);
      try {
        journal.execute('PRAGMA busy_timeout = 2000');
        final hasClaims = journal
            .select(
              "SELECT 1 FROM sqlite_schema WHERE type='table' AND name='bull_user_freeze_locks'",
            )
            .isNotEmpty;
        final managed = {
          if (hasClaims)
            for (final row in journal.select(
              'SELECT txid, vout FROM bull_user_freeze_locks',
            ))
              (txId: row['txid'] as String, vout: row['vout'] as int),
        };
        if (frozen.isEmpty && managed.isEmpty) continue;
        final wallet = await BdkFacade.createPublicWallet(
          model,
          recreateOnError: false,
        );
        try {
          final locked = {
            for (final output in wallet.listLockedOutpoints())
              _outpoint(output),
          };
          final desired = {
            ...attributed,
            ...managed.intersection(frozen),
            if (frozen.isNotEmpty)
              ...wallet
                  .listOutput()
                  .map((output) => _outpoint(output.outpoint))
                  .where(frozen.contains),
          };
          final acquire = desired.difference(locked);
          final release = managed.difference(desired);
          if (acquire.isEmpty && release.isEmpty) continue;
          if (!hasClaims) {
            journal.execute(
              'CREATE TABLE bull_user_freeze_locks (txid TEXT NOT NULL, vout INTEGER NOT NULL, PRIMARY KEY (txid, vout)) WITHOUT ROWID',
            );
          }
          // A durable claim precedes the native write. Locks already owned by another user of BDK are never claimed.
          for (final point in acquire) {
            journal.execute(
              'INSERT OR IGNORE INTO bull_user_freeze_locks VALUES (?, ?)',
              [point.txId, point.vout],
            );
            wallet.lockOutpoint(outpoint: _native(point));
          }
          for (final point in release.intersection(locked)) {
            wallet.unlockOutpoint(outpoint: _native(point));
          }
          if (acquire.isNotEmpty || release.any(locked.contains)) {
            final persister = bdk.Persister.newSqlite(path: path);
            try {
              if (!wallet.persist(persister: persister)) {
                throw StateError('BDK did not persist the wallet lock change');
              }
            } finally {
              persister.dispose();
            }
          }
          for (final point in release) {
            journal.execute(
              'DELETE FROM bull_user_freeze_locks WHERE txid = ? AND vout = ?',
              [point.txId, point.vout],
            );
          }
        } finally {
          wallet.dispose();
        }
      } finally {
        journal.dispose();
      }
    }
  }

  static Outpoint _outpoint(bdk.OutPoint point) =>
      (txId: point.txid.toString(), vout: point.vout);

  static bdk.OutPoint _native(Outpoint point) => bdk.OutPoint(
    txid: bdk.Txid.fromString(hex: point.txId),
    vout: point.vout,
  );
}
