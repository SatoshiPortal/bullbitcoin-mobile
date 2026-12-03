import 'package:bb_mobile/core/storage/sqlite_database.dart';
import 'package:bb_mobile/core/wallet/data/datasources/bdk_frozen_outpoints.dart';
import 'package:bb_mobile/core/wallet/data/datasources/wallet_metadata_datasource.dart';
import 'package:bb_mobile/core/wallet/domain/entities/outpoint.dart';
import 'package:bb_mobile/core/wallet/domain/no_spendable_utxo_exception.dart';
import 'package:bull_sdk/bdk.dart' as bdk;
import 'package:drift/drift.dart';

/// Persistence for user-frozen wallet outputs, backed by the `frozen_utxos`
/// drift table.
///
/// Drift is the durable intent. A write transaction holds the SQLite writer lock while changing the native mirrors.
class FrozenWalletUtxoDatasource {
  final SqliteDatabase _db;
  bool _needsRecovery = true;
  final Future<void> Function(List<WalletFreezeRow>, {String? walletId})
  _reconcile;

  FrozenWalletUtxoDatasource({
    required SqliteDatabase db,
    Future<void> Function(List<WalletFreezeRow>, {String? walletId})? reconcile,
  }) : _db = db,
       _reconcile =
           reconcile ??
           BdkFrozenOutpoints(WalletMetadataDatasource(sqlite: db)).reconcile;

  Future<void> _change(Future<void> Function() write) async {
    _needsRecovery = true;
    try {
      await _db.transaction(() async {
        await write();
        await _reconcile(await _rows());
      });
      _needsRecovery = false;
    } catch (_) {
      // Drift rolled back or the commit outcome was ambiguous. Repair from its actual committed rows.
      await reconcile();
      rethrow;
    }
  }

  Future<T> _guard<T>(
    Future<T> Function(List<WalletFreezeRow>) operation,
  ) => _db.transaction(() async {
    // A write statement obtains SQLite's writer lock even when there are zero rows, across connections and isolates.
    await _db.customStatement('UPDATE frozen_utxos SET vout = vout WHERE 0');
    return operation(await _rows());
  });

  Future<void> reconcile({String? walletId}) => _guard((rows) async {
    if (walletId != null && rows.isEmpty && !_needsRecovery) return;
    await _reconcile(rows, walletId: _needsRecovery ? null : walletId);
    _needsRecovery = false;
  });

  Future<void> _recover(List<WalletFreezeRow> rows) async {
    if (!_needsRecovery) return;
    await _reconcile(rows);
    _needsRecovery = false;
  }

  /// Recheck the actual inputs immediately before signing; freeze and unfreeze writers share this SQLite lock.
  Future<T> signIfSpendable<T>(
    String psbt,
    Future<T> Function() sign, {
    Set<Outpoint> originalInputs = const {},
  }) => _guard((rows) async {
    await _recover(rows);
    if (rows.isNotEmpty) {
      final frozen = {for (final row in rows) (txId: row.txId, vout: row.vout)};
      frozen.removeAll(originalInputs);
      final parsed = bdk.Psbt(psbtBase64: psbt);
      try {
        final tx = parsed.extractTxUncheckedFeeRate();
        try {
          for (final input in tx.input()) {
            final prev = input.previousOutput;
            if (frozen.contains((
              txId: prev.txid.toString(),
              vout: prev.vout,
            ))) {
              throw NoSpendableUtxoException(
                'Cannot sign a transaction spending a frozen output',
              );
            }
          }
        } finally {
          tx.dispose();
        }
      } finally {
        parsed.dispose();
      }
    }
    return sign();
  });

  /// Upserts a freeze row per outpoint, attributed to [walletId] (the wallet
  /// origin). All-or-nothing via a single batch.
  Future<void> freezeOutpoints({
    required String walletId,
    required List<Outpoint> outpoints,
  }) async {
    if (outpoints.isEmpty) return;
    await _change(
      () => _db.batch((batch) {
        for (final outpoint in outpoints) {
          batch.insert(
            _db.frozenUtxos,
            FrozenUtxosCompanion.insert(
              walletId: walletId,
              txId: outpoint.txId,
              vout: outpoint.vout,
            ),
            mode: InsertMode.insertOrReplace,
          );
        }
      }),
    );
  }

  /// Deletes the freeze rows for the given outpoints.
  ///
  /// Matched by outpoint only — symmetric with exclusion ([getAllFrozen]),
  /// which is also by outpoint. [walletId] is intentionally NOT in the
  /// predicate: a coin shown as frozen must always be unfreezable, even when
  /// its row carries a different `walletId` than the unfreezing wallet's origin
  /// (e.g. a BIP329 import stored unattributed as `walletId = ''`, or under a
  /// sibling origin). An outpoint is globally unique, so this removes only that
  /// coin's freeze.
  Future<void> unfreezeOutpoints({
    required String walletId,
    required List<Outpoint> outpoints,
  }) async {
    if (outpoints.isEmpty) return;
    await _change(
      () => _db.batch((batch) {
        for (final outpoint in outpoints) {
          batch.deleteWhere(
            _db.frozenUtxos,
            (row) =>
                row.txId.equals(outpoint.txId) & row.vout.equals(outpoint.vout),
          );
        }
      }),
    );
  }

  /// Returns the frozen outpoints attributed to a wallet.
  Future<List<Outpoint>> getFrozenOutpoints({required String walletId}) async {
    final rows = await (_db.select(
      _db.frozenUtxos,
    )..where((row) => row.walletId.equals(walletId))).get();
    return rows.map((row) => (txId: row.txId, vout: row.vout)).toList();
  }

  /// Returns every frozen row across all wallets, each tagged with the
  /// `walletId` that froze it. `walletId` IS the wallet origin (`wallet.id =>
  /// origin`, e.g. `wpkh([0f36572d/84h/1h/0h])`), so this is the global,
  /// wallet-attributed freeze set the BIP329 export projects to `spendable`.
  Future<List<({String walletId, String txId, int vout})>> getAllFrozen() =>
      !_needsRecovery
      ? _rows()
      : _guard((rows) async {
          await _recover(rows);
          return rows;
        });

  Future<List<WalletFreezeRow>> _rows() async {
    final rows = await _db.select(_db.frozenUtxos).get();
    return rows
        .map((row) => (walletId: row.walletId, txId: row.txId, vout: row.vout))
        .toList();
  }
}
