import 'package:primitives/primitives.dart';

/// Persisted identifier of a network Mempool can reach.
///
/// The enum name is the stored value: it must not change once published, and
/// it is the same vocabulary `mempool_settings` already carries. The code is
/// chain-qualified on purpose — `Network.name` collides between the two chains
/// (`BitcoinNetwork.mainnet.name == LiquidNetwork.mainnet.name`), so a plain
/// network name can never identify a stored server.
enum MempoolNetworkCode {
  bitcoinMainnet,
  bitcoinTestnet,
  liquidMainnet,
  liquidTestnet;

  /// The value stored in `mempool_servers.network` and `mempool_settings`.
  String get code => name;

  Network get network => switch (this) {
    MempoolNetworkCode.bitcoinMainnet => BitcoinNetwork.mainnet,
    MempoolNetworkCode.bitcoinTestnet => BitcoinNetwork.testnet,
    MempoolNetworkCode.liquidMainnet => LiquidNetwork.mainnet,
    MempoolNetworkCode.liquidTestnet => LiquidNetwork.testnet,
  };

  /// The stored code for [network], or `null` when Mempool has no public
  /// explorer for it (signet, regtest).
  static MempoolNetworkCode? encode(Network network) => switch (network) {
    BitcoinNetwork.mainnet => MempoolNetworkCode.bitcoinMainnet,
    BitcoinNetwork.testnet => MempoolNetworkCode.bitcoinTestnet,
    LiquidNetwork.mainnet => MempoolNetworkCode.liquidMainnet,
    LiquidNetwork.testnet => MempoolNetworkCode.liquidTestnet,
    BitcoinNetwork.regtest ||
    BitcoinNetwork.signet ||
    LiquidNetwork.regtest => null,
  };

  /// Decodes a stored value, or `null` when it is unknown to this build.
  static MempoolNetworkCode? tryFromCode(String code) =>
      MempoolNetworkCode.values.asNameMap()[code];
}
