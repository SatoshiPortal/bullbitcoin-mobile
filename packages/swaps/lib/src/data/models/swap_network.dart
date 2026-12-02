import 'package:primitives/primitives.dart';
import 'package:swaps/src/domain/entities/swap.dart';

/// The network a swap of [type] acts on, in [environment].
///
/// The chain is fixed by the swap type; only the environment depends on the
/// caller. A chain swap names its sending side first (`liquidToBitcoin` sends
/// L-BTC), so that is the chain the entity carries — the receiving side stays
/// derivable from the swap direction where a caller needs it.
Network swapNetworkForType(SwapType type, NetworkEnv environment) {
  final isLiquid = switch (type) {
    SwapType.lightningToBitcoin ||
    SwapType.bitcoinToLightning ||
    SwapType.bitcoinToLiquid => false,
    SwapType.lightningToLiquid ||
    SwapType.liquidToLightning ||
    SwapType.liquidToBitcoin => true,
  };
  return swapNetwork(environment, isLiquid: isLiquid);
}

/// The chain-typed [Network] for [environment], refusing signet exactly like
/// `BoltzNetwork.fromEnvironment`: swaps have no signet network.
Network swapNetwork(NetworkEnv environment, {required bool isLiquid}) {
  if (isLiquid) {
    return switch (environment) {
      NetworkEnv.mainnet => LiquidNetwork.mainnet,
      NetworkEnv.testnet => LiquidNetwork.testnet,
      NetworkEnv.regtest => LiquidNetwork.regtest,
      NetworkEnv.signet => throw ArgumentError('Unsupported swap network'),
    };
  }
  return switch (environment) {
    NetworkEnv.mainnet => BitcoinNetwork.mainnet,
    NetworkEnv.testnet => BitcoinNetwork.testnet,
    NetworkEnv.regtest => BitcoinNetwork.regtest,
    NetworkEnv.signet => throw ArgumentError('Unsupported swap network'),
  };
}
