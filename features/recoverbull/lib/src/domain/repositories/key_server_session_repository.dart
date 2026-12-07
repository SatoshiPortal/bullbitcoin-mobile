import 'package:primitives/primitives.dart';
import 'package:meta/meta.dart';

import '../recoverbull_failure.dart';
import 'key_server_repository.dart';

abstract interface class KeyServerSessionRepository {
  /// [server] must satisfy the key-server transport policy of [network]: HTTP
  /// to an onion service, and HTTPS only for a hosted regtest stack.
  @useResult
  Future<Result<KeyServerRepository, RecoverBullFailure>> open(
    Uri server, {
    BitcoinNetwork? network,
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  });
}
