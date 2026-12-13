import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:rust_bindings/lwk.dart' as lwk;
import 'package:primitives/primitives.dart';

import '../../domain/sync_failure.dart';

/// Consumer authorization against the captured wallet network, not URI parsing.
/// Testnet and regtest Base58 encodings are ambiguous; regtest accepts only its
/// distinct witness HRP. Historical testnet Base58 behavior is unchanged.
Future<Result<void, SyncFailure>> validateAddress(
  String address,
  Network network,
) async {
  switch (network) {
    case BitcoinNetwork.signet:
      return const Err(SyncUnsupportedNetworkFailure());
    case BitcoinNetwork():
      if (network == BitcoinNetwork.regtest &&
          !address.toLowerCase().startsWith('bcrt1')) {
        return const Err(SyncInvalidAddressFailure());
      }
      final expected = switch (network) {
        BitcoinNetwork.mainnet => bdk.Network.bitcoin,
        // SHRINCSnet prototype, testnet mode runs on the signet genesis.
        BitcoinNetwork.testnet => bdk.Network.signet,
        BitcoinNetwork.regtest => bdk.Network.regtest,
        BitcoinNetwork.signet => throw StateError('Signet was refused'),
      };
      try {
        final parsed = bdk.Address(address: address, network: expected);
        try {
          return parsed.isValidForNetwork(network: expected)
              ? const Ok(null)
              : const Err(SyncInvalidAddressFailure());
        } finally {
          parsed.dispose();
        }
      } on Exception {
        return const Err(SyncInvalidAddressFailure());
      }
    case LiquidNetwork():
      final expected = switch (network) {
        LiquidNetwork.mainnet => lwk.LiquidNetwork.mainnet,
        LiquidNetwork.testnet => lwk.LiquidNetwork.testnet,
        LiquidNetwork.regtest => lwk.LiquidNetwork.regtest,
      };
      try {
        return await lwk.Address.validate(addressString: address) == expected
            ? const Ok(null)
            : const Err(SyncInvalidAddressFailure());
      } on Exception {
        return const Err(SyncInvalidAddressFailure());
      }
  }
}
