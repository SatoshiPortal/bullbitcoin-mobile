import 'package:mempool/src/domain/entities/mempool_server.dart';
import 'package:mempool/src/domain/mempool_failure.dart';
import 'package:mempool/src/domain/repositories/mempool_server_repository.dart';
import 'package:mempool/src/data/mempool_dao.dart';
import 'package:mempool/src/data/mempool_network_code.dart';
import 'package:mempool/src/data/models/mempool_server_model.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';

class DriftMempoolServerRepository implements MempoolServerRepository {
  final MempoolDao _datasource;

  DriftMempoolServerRepository({
    required MempoolDao mempoolServerStorageDatasource,
  }) : _datasource = mempoolServerStorageDatasource;

  @override
  Future<Result<void, MempoolFailure>> save(MempoolServer server) async {
    final model = MempoolServerModel.fromEntity(server);
    if (model == null) {
      return Err(MempoolUnsupportedNetworkFailure(server.network));
    }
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
    final code = MempoolNetworkCode.encode(network);
    if (code == null) return Err(MempoolUnsupportedNetworkFailure(network));
    try {
      final model = await _datasource.fetchCustomServerByNetwork(code);
      if (model == null) return const Ok(null);
      final server = model.toEntity();
      if (server == null) {
        return Err(
          MempoolLoadFailure(
            MempoolServerKind.custom,
            'Unknown stored network code: ${model.network}',
          ),
        );
      }
      return Ok(server);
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
    final code = MempoolNetworkCode.encode(network);
    if (code == null) return Err(MempoolUnsupportedNetworkFailure(network));
    try {
      final model = await _datasource.fetchDefaultServerByNetwork(code);
      if (model == null) {
        return const Err(
          MempoolLoadFailure(
            MempoolServerKind.defaultServer,
            'No default mempool server found',
          ),
        );
      }
      final server = model.toEntity();
      if (server == null) {
        return Err(
          MempoolLoadFailure(
            MempoolServerKind.defaultServer,
            'Unknown stored network code: ${model.network}',
          ),
        );
      }
      return Ok(server);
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
    final code = MempoolNetworkCode.encode(network);
    if (code == null) return Err(MempoolUnsupportedNetworkFailure(network));
    try {
      final deleted = await _datasource.deleteCustomServer(code);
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
}
