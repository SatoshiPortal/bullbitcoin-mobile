import 'network.dart';
import 'regtest_profile.dart';

/// Permission on a concrete chain; consent and backend readiness still apply.
enum NetworkCapability {
  softwareWallet,
  exchange,

  /// Lightning and cross-chain swaps through the exchange's swap service.
  orderSwaps,
  swaps,
  automaticSwaps,
  payjoin,
  hardwareWallet,
  ark,
  silentPayments,
  publicExplorer,
  publicFeeEstimates,
}

/// Pure policy. A feature owns the failure it returns when permission is absent.
abstract final class NetworkCapabilities {
  /// Only a regtest with its own explorers has them.
  static final _regtestExplorers = _explorersOf(
    RegtestProfile.fromBuildEnvironment(),
  );

  static ({bool bitcoin, bool liquid}) _explorersOf(RegtestProfile? regtest) =>
      (
        bitcoin: regtest?.explorerBitcoin != null,
        liquid: regtest?.explorerLiquid != null,
      );

  static bool supports(Network network, NetworkCapability capability) =>
      switch (network) {
        BitcoinNetwork.mainnet ||
        BitcoinNetwork.testnet => switch (capability) {
          NetworkCapability.ark => false,
          NetworkCapability.softwareWallet ||
          NetworkCapability.exchange ||
          NetworkCapability.orderSwaps ||
          NetworkCapability.swaps ||
          NetworkCapability.automaticSwaps ||
          NetworkCapability.payjoin ||
          NetworkCapability.hardwareWallet ||
          NetworkCapability.silentPayments ||
          NetworkCapability.publicExplorer ||
          NetworkCapability.publicFeeEstimates => true,
        },
        LiquidNetwork.mainnet || LiquidNetwork.testnet => switch (capability) {
          NetworkCapability.payjoin ||
          NetworkCapability.ark ||
          NetworkCapability.silentPayments => false,
          NetworkCapability.softwareWallet ||
          NetworkCapability.exchange ||
          NetworkCapability.orderSwaps ||
          NetworkCapability.swaps ||
          NetworkCapability.automaticSwaps ||
          NetworkCapability.hardwareWallet ||
          NetworkCapability.publicExplorer ||
          NetworkCapability.publicFeeEstimates => true,
        },
        BitcoinNetwork.regtest => switch (capability) {
          NetworkCapability.softwareWallet ||
          NetworkCapability.ark ||
          NetworkCapability.swaps ||
          NetworkCapability.payjoin ||
          NetworkCapability.silentPayments => true,
          NetworkCapability.exchange ||
          NetworkCapability.orderSwaps ||
          NetworkCapability.automaticSwaps ||
          NetworkCapability.hardwareWallet ||
          NetworkCapability.publicFeeEstimates => false,
          NetworkCapability.publicExplorer => _regtestExplorers.bitcoin,
        },
        LiquidNetwork.regtest => switch (capability) {
          NetworkCapability.softwareWallet || NetworkCapability.swaps => true,
          NetworkCapability.publicExplorer => _regtestExplorers.liquid,
          _ => false,
        },
        BitcoinNetwork.signet => false,
      };
}
