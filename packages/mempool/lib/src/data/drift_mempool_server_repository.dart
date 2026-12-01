import 'package:bull_logger/bull_logger.dart';
import 'package:mempool/src/data/mempool_dao.dart';
import 'package:mempool/src/data/models/mempool_server_model.dart';
import 'package:mempool/src/domain/entities/mempool_server.dart';
import 'package:mempool/src/domain/mempool_failure.dart';
import 'package:mempool/src/domain/repositories/mempool_server_repository.dart';
import 'package:primitives/primitives.dart';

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
      log.severe(message: 'Failed to save mempool server', error: e, trace: st);
      return Err(MempoolSaveFailure(e.toString()));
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
        error: e,
        trace: st,
      );
      return Err(MempoolLoadFailure(MempoolServerKind.custom, e.toString()));
    }
  }

  @override
  Future<Result<MempoolServer, MempoolFailure>> fetchDefaultServer(
    Network network,
  ) async {
    if (!_supportsExplorer(network)) {
      return Err(MempoolUnsupportedNetworkFailure(network));
    }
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
        error: e,
        trace: st,
      );
      return Err(
        MempoolLoadFailure(MempoolServerKind.defaultServer, e.toString()),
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
        error: e,
        trace: st,
      );
      return Err(MempoolDeleteFailure(e.toString()));
    }
  }

  static bool _supportsExplorer(Network network) =>
      NetworkCapabilities.supports(network, NetworkCapability.publicExplorer);
}
