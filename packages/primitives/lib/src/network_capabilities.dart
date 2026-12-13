import 'network.dart';

/// Permission on a concrete chain; consent and backend readiness still apply.
enum NetworkCapability {
  softwareWallet,
  exchange,
  swaps,
  automaticSwaps,
  payjoin,
  hardwareWallet,
  ark,
  silentPayments,

  /// Post-Apocalypse P2MR and OP_CHECKSHRINCS wallet.
  p2mr,
  publicExplorer,
  publicFeeEstimates,
}

/// Pure policy. A feature owns the failure it returns when permission is absent.
abstract final class NetworkCapabilities {
  static bool supports(Network network, NetworkCapability capability) =>
      switch (network) {
        BitcoinNetwork.mainnet => switch (capability) {
          NetworkCapability.ark || NetworkCapability.p2mr => false,
          NetworkCapability.softwareWallet ||
          NetworkCapability.exchange ||
          NetworkCapability.swaps ||
          NetworkCapability.automaticSwaps ||
          NetworkCapability.payjoin ||
          NetworkCapability.hardwareWallet ||
          NetworkCapability.silentPayments ||
          NetworkCapability.publicExplorer ||
          NetworkCapability.publicFeeEstimates => true,
        },
        BitcoinNetwork.testnet => switch (capability) {
          NetworkCapability.ark => false,
          NetworkCapability.softwareWallet ||
          NetworkCapability.exchange ||
          NetworkCapability.swaps ||
          NetworkCapability.automaticSwaps ||
          NetworkCapability.payjoin ||
          NetworkCapability.hardwareWallet ||
          NetworkCapability.silentPayments ||
          NetworkCapability.p2mr ||
          NetworkCapability.publicExplorer ||
          NetworkCapability.publicFeeEstimates => true,
        },
        LiquidNetwork.mainnet || LiquidNetwork.testnet => switch (capability) {
          NetworkCapability.payjoin ||
          NetworkCapability.ark ||
          NetworkCapability.silentPayments ||
          NetworkCapability.p2mr => false,
          NetworkCapability.softwareWallet ||
          NetworkCapability.exchange ||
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
          NetworkCapability.p2mr => true,
          NetworkCapability.exchange ||
          NetworkCapability.automaticSwaps ||
          NetworkCapability.hardwareWallet ||
          NetworkCapability.silentPayments ||
          NetworkCapability.publicExplorer ||
          NetworkCapability.publicFeeEstimates => false,
        },
        LiquidNetwork.regtest =>
          capability == NetworkCapability.softwareWallet ||
              capability == NetworkCapability.swaps,
        BitcoinNetwork.signet => false,
      };
}
