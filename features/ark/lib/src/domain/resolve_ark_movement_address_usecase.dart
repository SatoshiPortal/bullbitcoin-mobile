import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';

/// Ark movement targets are untyped historical strings. Only a validated plain
/// Bitcoin address should open an identifier sheet; invoices and Ark-specific
/// references remain copy-only. Shared test-network encodings cannot prove a
/// historical explorer network.
final class ResolveArkMovementAddressUsecase {
  final Future<Result<void, SyncFailure>> Function(String, Network) _validate;

  const ResolveArkMovementAddressUsecase([this._validate = validateAddress]);

  Future<({BitcoinNetwork? explorer})?> execute(String address) async {
    if (await _validate(address, BitcoinNetwork.mainnet) is Ok) {
      return (explorer: BitcoinNetwork.mainnet);
    }
    for (final network in [BitcoinNetwork.regtest, BitcoinNetwork.testnet]) {
      if (await _validate(address, network) is Ok) return (explorer: null);
    }
    return null;
  }
}
