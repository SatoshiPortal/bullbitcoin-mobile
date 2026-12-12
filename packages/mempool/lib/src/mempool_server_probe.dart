import 'package:mempool/src/data/http_mempool_server_validator.dart';
import 'package:mempool/src/domain/mempool_failure.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

/// A read-only, direct check of a Mempool server, without opening its store or
/// starting Tor. Onion endpoints and redirects are refused before following
/// them, so an onion hostname cannot leak to the system resolver.
abstract final class MempoolServerProbe {
  @useResult
  static Future<Result<void, MempoolFailure>> check({
    required String address,
    required bool enableSsl,
    required BitcoinNetwork network,
    Duration timeout = const Duration(seconds: 15),
  }) => HttpMempoolServerValidator.probeClearnet(
    address: address,
    enableSsl: enableSsl,
    network: network,
    timeout: timeout,
  );
}
