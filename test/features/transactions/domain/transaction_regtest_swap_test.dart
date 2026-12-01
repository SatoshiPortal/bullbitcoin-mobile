import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, Network, NetworkEnv;
import 'package:transactions/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swaps/swaps.dart';

void main() {
  for (final environment in [
    NetworkEnv.mainnet,
    NetworkEnv.testnet,
    NetworkEnv.regtest,
  ]) {
    for (final type in [
      SwapType.lightningToBitcoin,
      SwapType.lightningToLiquid,
    ]) {
      test(
        'swap-only ${environment.name} ${type.name} respects explorer policy',
        () {
          final swap = Swap.lnReceive(
            id: 'public-id001',
            type: type,
            status: SwapStatus.completed,
            network: _network(environment, type),
            keyIndex: 0,
            creationTime: DateTime.utc(2026),
            receiveWalletId: 'public-wallet',
            invoice: 'public-placeholder',
            receiveTxid: 'public-tx',
          );
          final transaction = Transaction(swap: swap);
          expect(transaction.txId, 'public-tx');
          expect(
            transaction.supportsPublicExplorer,
            environment != NetworkEnv.regtest,
          );
        },
      );
    }
  }
}

Network _network(NetworkEnv environment, SwapType type) {
  final bitcoin = type == SwapType.lightningToBitcoin;
  return switch (environment) {
    NetworkEnv.mainnet =>
      bitcoin ? BitcoinNetwork.mainnet : LiquidNetwork.mainnet,
    NetworkEnv.testnet =>
      bitcoin ? BitcoinNetwork.testnet : LiquidNetwork.testnet,
    NetworkEnv.regtest =>
      bitcoin ? BitcoinNetwork.regtest : LiquidNetwork.regtest,
    NetworkEnv.signet => throw ArgumentError('Swap tests do not use signet'),
  };
}
