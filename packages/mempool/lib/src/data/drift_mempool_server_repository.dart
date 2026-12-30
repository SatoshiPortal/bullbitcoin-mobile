import 'package:bull_logger/bull_logger.dart';
import 'package:drift/drift.dart' show DriftWrappedException;
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:mempool/src/data/mempool_dao.dart';
import 'package:mempool/src/data/models/mempool_server_model.dart';
import 'package:mempool/src/domain/entities/mempool_server.dart';
import 'package:mempool/src/domain/mempool_failure.dart';
import 'package:mempool/src/domain/repositories/mempool_server_repository.dart';
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

/// Unwraps the exception drift adds around the engine's own so a background
/// isolate's [DriftRemoteException] or a [DriftWrappedException] still yields
/// its [SqliteException] result code without inspecting message text.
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

/// A storage error described without its text: a [SqliteException] quotes the
/// statement parameters, which here include a custom server URL.
String _describe(Object error) {
  final sqlite = _sqliteException(error);
  return sqlite != null
      ? '${sqlite.runtimeType} code=${sqlite.resultCode}'
      : error.runtimeType.toString();
}

class DriftMempoolServerRepository implements MempoolServerRepository {
  final MempoolDao _datasource;

  DriftMempoolServerRepository({
    required MempoolDao mempoolServerStorageDatasource,
  }) : _datasource = mempoolServerStorageDatasource;

  @override
  Future<Result<void, MempoolFailure>> save(MempoolServer server) async {
    if (!_supportsExplorer(server.network)) {
      return Err(MempoolUnsupportedNetworkFailure(server.network));
    }
    final model = MempoolServerModel.fromEntity(server);
    try {
      await _datasource.store(model);
      return const Ok(null);
    } catch (e, st) {
      log.severe(
        message: 'Failed to save mempool server',
        error: _describe(e),
        trace: st,
      );
      return Err(MempoolSaveFailure(_describe(e)));
    }
  }

  @override
  Future<Result<MempoolServer?, MempoolFailure>> fetchCustomServer(
    Network network,
  ) async {
    if (!_supportsExplorer(network)) {
      return Err(MempoolUnsupportedNetworkFailure(network));
    }
    try {
      final row = await _datasource.fetchCustomServerByNetwork(network);
      if (row == null) return const Ok(null);
      final model = MempoolServerModel.fromSqlite(row);
      if (model == null) {
        return Err(
          MempoolLoadFailure(
            MempoolServerKind.custom,
            'Unknown stored network code: ${row.network}',
          ),
        );
      }
      return Ok(model.toEntity());
    } catch (e, st) {
      log.severe(
        message: 'Failed to fetch custom mempool server',
        error: _describe(e),
        trace: st,
      );
      return Err(MempoolLoadFailure(MempoolServerKind.custom, _describe(e)));
    }
  }

  @override
  Future<Result<MempoolServer, MempoolFailure>> fetchDefaultServer(
    Network network,
  ) async {
    if (!_supportsExplorer(network)) {
      return Err(MempoolUnsupportedNetworkFailure(network));
    }
    // Chosen by the build, so it is never stored: a stored one could outlive
    // the regtest it belongs to.
    if (network.env == NetworkEnv.regtest) return _regtestServer(network);
    try {
      final row = await _datasource.fetchDefaultServerByNetwork(network);
      if (row == null) {
        return const Err(
          MempoolLoadFailure(
            MempoolServerKind.defaultServer,
            'No default mempool server found',
          ),
        );
      }
      final model = MempoolServerModel.fromSqlite(row);
      if (model == null) {
        return Err(
          MempoolLoadFailure(
            MempoolServerKind.defaultServer,
            'Unknown stored network code: ${row.network}',
          ),
        );
      }
      return Ok(model.toEntity());
    } catch (e, st) {
      log.severe(
        message: 'Failed to fetch default mempool server',
        error: _describe(e),
        trace: st,
      );
      return Err(
        MempoolLoadFailure(MempoolServerKind.defaultServer, _describe(e)),
      );
    }
  }

  @override
  Future<Result<void, MempoolFailure>> deleteCustomServer(
    Network network,
  ) async {
    if (!_supportsExplorer(network)) {
      return Err(MempoolUnsupportedNetworkFailure(network));
    }
    try {
      final deleted = await _datasource.deleteCustomServer(network);
      if (!deleted) return const Err(MempoolDeleteFailure('No row deleted'));
      return const Ok(null);
    } catch (e, st) {
      log.severe(
        message: 'Failed to delete custom mempool server',
        error: _describe(e),
        trace: st,
      );
      return Err(MempoolDeleteFailure(_describe(e)));
    }
  }

  static Result<MempoolServer, MempoolFailure> _regtestServer(Network network) {
    final regtest = RegtestProfile.fromBuildEnvironment();
    final explorer = switch (network) {
      BitcoinNetwork() => regtest?.explorerBitcoin,
      LiquidNetwork() => regtest?.explorerLiquid,
    };
    if (explorer == null) {
      return Err(MempoolUnsupportedNetworkFailure(network));
    }
    final (:cleanUrl, :enableSsl) = MempoolUrlParser.parse(explorer.toString());
    return Ok(
      MempoolServer.existing(
        url: cleanUrl,
        network: network,
        isCustom: false,
        enableSsl: enableSsl,
      ),
    );
  }

  static bool _supportsExplorer(Network network) =>
      NetworkCapabilities.supports(network, NetworkCapability.publicExplorer);
}
