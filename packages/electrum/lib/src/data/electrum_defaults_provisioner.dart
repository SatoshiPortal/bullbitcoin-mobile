import 'package:electrum/src/domain/regtest_electrum_profile.dart';
import 'package:electrum/src/storage/electrum_dao.dart';
import 'package:electrum/src/storage/electrum_servers_table.drift.dart';
import 'package:electrum/src/storage/electrum_settings_table.drift.dart';
import 'package:electrum/src/domain/electrum_failure.dart';
import 'package:electrum/src/domain/electrum_server_network.dart';
import 'package:drift/drift.dart';
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

/// Delays tried after transaction entry was refused by a competing writer.
///
/// One immediate attempt plus these four retries is bounded to 180 ms of
/// scheduled delay. The busy handler cannot be relied on: it stops early here,
/// so a short write transaction from another connection still reports
/// `SQLITE_BUSY` immediately.
const _entryContentionRetryDelays = [
  Duration(milliseconds: 10),
  Duration(milliseconds: 20),
  Duration(milliseconds: 50),
  Duration(milliseconds: 100),
];

/// Maintains managed endpoints during foreground bootstrap.
/// Only the explicit foreground entry point may write.
class ElectrumDefaultsProvisioner {
  final ElectrumDao _database;
  final bool _readOnly;
  ElectrumDefaultsProvisioner(
    GeneratedDatabase database, {
    this._readOnly = false,
  }) : _database = ElectrumDao(database);

  Future<Result<void, ElectrumFailure>> prepareForegroundStorage(
    NetworkEnv environment, {
    RegtestElectrumProfile? regtestProfile,
  }) async {
    if (_readOnly || environment == NetworkEnv.signet) {
      return const Err(ElectrumStorageNotReadyFailure());
    }
    final RegtestElectrumProfile? profile;
    try {
      profile = environment == NetworkEnv.regtest
          ? regtestProfile ?? RegtestElectrumProfile.fromBuildEnvironment()
          : null;
    } on FormatException {
      return const Err(ElectrumLoadFailure());
    }
    return _prepare(environment, profile);
  }

  Future<Result<void, ElectrumFailure>> _prepare(
    NetworkEnv environment,
    RegtestElectrumProfile? regtestProfile,
  ) async {
    for (var attempt = 0; ; attempt++) {
      // Drift acquires the write transaction before it runs the callback, so
      // this stays false only when the attempt was refused at its entry. A
      // failure raised inside the callback is not contention and is reported.
      var enteredTransaction = false;
      try {
        if (environment == NetworkEnv.mainnet) {
          final retired = _database.serverRows.filter(
            _database.retiredMainnetDefault,
          );
          if (await retired.exists()) {
            await _database.transaction(() async {
              enteredTransaction = true;
              await retired.delete();
            });
          }
        }
        if (environment == NetworkEnv.regtest) {
          final profile =
              regtestProfile ?? RegtestElectrumProfile.fromBuildEnvironment();
          await _database.transaction(() async {
            enteredTransaction = true;
            for (final network in [
              ElectrumServerNetwork.bitcoinRegtest,
              ElectrumServerNetwork.liquidRegtest,
            ]) {
              final endpoint = profile.endpoint(isLiquid: network.isLiquid);
              final defaults = await _database.serverRows
                  .filter(
                    (f) =>
                        f.network.equals(network.storageName) &
                        f.isCustom(false),
                  )
                  .get();
              final priority = defaults.isEmpty ? 0 : defaults.first.priority;
              await _database
                  .into(_database.electrumSettings)
                  .insert(
                    ElectrumSettingsRow(
                      network: network,
                      validateDomain: true,
                      stopGap: 20,
                      timeout: 5,
                      retry: 5,
                    ),
                    mode: InsertMode.insertOrIgnore,
                  );
              await _database
                  .into(_database.electrumServers)
                  .insert(
                    ElectrumServerRow(
                      url: endpoint,
                      network: network.storageName,
                      priority: priority,
                      isCustom: false,
                    ),
                    mode: InsertMode.insertOrIgnore,
                  );
              // Defaults are profile-owned; custom endpoints are never changed.
              await _database.serverRows
                  .filter(
                    (f) =>
                        f.network.equals(network.storageName) &
                        f.isCustom(false) &
                        f.url.not.equals(endpoint),
                  )
                  .delete();
            }
          });
        }
        return const Ok(null);
      } on Exception catch (error) {
        if (enteredTransaction ||
            attempt == _entryContentionRetryDelays.length ||
            !_isEntryContention(error)) {
          return const Err(ElectrumSaveFailure());
        }
        await Future<void>.delayed(_entryContentionRetryDelays[attempt]);
      }
    }
  }
}

/// The statement drift uses to acquire the write transaction.
///
/// A refusal of any other statement, including the parent connection open that
/// drift performs before it creates the transaction, is not contention on this
/// transaction's entry.
const _transactionEntryStatement = 'BEGIN IMMEDIATE';

/// Whether [error] is SQLite refusing this transaction's entry because another
/// writer holds the database.
///
/// Only `SQLITE_BUSY` (result code 5) while running
/// [_transactionEntryStatement] is retried. `SQLITE_LOCKED` (6), a failure
/// while opening the parent connection, a rollback failure or a failure raised
/// after the transaction callback started describe a different problem and are
/// reported as failures.
bool _isEntryContention(Exception error) {
  final failure = _sqliteException(error);
  return failure != null &&
      failure.resultCode == 5 &&
      failure.causingStatement == _transactionEntryStatement;
}

/// Unwraps the exception drift and sqflite layers add around the engine's own.
///
/// A local connection throws [SqliteException] directly, a background isolate
/// reports it as [DriftRemoteException.remoteCause], and drift can add context
/// with [DriftWrappedException.cause]. The chain is walked until an engine
/// exception is found, without classifying on message text.
SqliteException? _sqliteException(Object error) {
  Object? current = error;
  final seen = <Object>{};
  while (current != null && seen.add(current)) {
    switch (current) {
      case SqliteException():
        return current;
      case DriftRemoteException(:final remoteCause):
        current = remoteCause;
      case DriftWrappedException(:final cause):
        current = cause;
      case _:
        return null;
    }
  }
  return null;
}
