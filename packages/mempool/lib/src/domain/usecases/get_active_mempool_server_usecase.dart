import 'package:mempool/src/domain/entities/mempool_server.dart';
import 'package:mempool/src/domain/mempool_failure.dart';
import 'package:mempool/src/domain/repositories/mempool_server_repository.dart';
import 'package:primitives/primitives.dart';
import 'package:meta/meta.dart';

class GetActiveMempoolServerUsecase {
  final MempoolServerRepository _serverRepository;

  GetActiveMempoolServerUsecase({required this._serverRepository});

  @useResult
  Future<Result<MempoolServer, MempoolFailure>> execute(Network network) async {
    if (!NetworkCapabilities.supports(
      network,
      NetworkCapability.publicExplorer,
    )) {
      return Err(MempoolUnsupportedNetworkFailure(network));
    }

    final customResult = await _serverRepository.fetchCustomServer(network);
    if (customResult case Ok(:final value) when value != null) {
      return Ok(value);
    }
    if (customResult case Err(:final failure)) {
      return Err(failure);
    }

    return _serverRepository.fetchDefaultServer(network);
  }
}
