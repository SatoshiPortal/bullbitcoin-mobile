import 'package:mempool/src/domain/entities/mempool_server.dart';
import 'package:mempool/src/domain/mempool_failure.dart';
import 'package:primitives/primitives.dart';
import 'package:meta/meta.dart';

abstract class MempoolServerRepository {
  @useResult
  Future<Result<void, MempoolFailure>> save(MempoolServer server);

  @useResult
  Future<Result<MempoolServer?, MempoolFailure>> fetchCustomServer(
    Network network,
  );

  @useResult
  Future<Result<MempoolServer, MempoolFailure>> fetchDefaultServer(
    Network network,
  );

  @useResult
  Future<Result<void, MempoolFailure>> deleteCustomServer(Network network);
}
