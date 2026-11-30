import 'package:primitives/primitives.dart';
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/data/models/swap_network.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:test/test.dart';

/// The domain entity now carries a whole [Network]; the persisted model only
/// keeps a boolean. These tests pin both directions of that translation for
/// every swap type on Bitcoin and Liquid.
void main() {
  group('Swap -> SwapModel -> Swap keeps the full network', () {
    for (final type in SwapType.values) {
      for (final environment in [
        NetworkEnv.mainnet,
        NetworkEnv.testnet,
        NetworkEnv.regtest,
      ]) {
        test('${type.name} on ${environment.name}', () {
          final network = swapNetworkForType(type, environment);
          final original = _swap(type, network);
          final model = SwapModel.fromEntity(original);

          // The physical flag is exactly "testnet", so regtest stores false
          // like mainnet and is only recoverable from the store context.
          expect(
            model.isTestnet,
            environment == NetworkEnv.testnet,
            reason: 'is_testnet for ${type.name} on ${environment.name}',
          );

          if (environment == NetworkEnv.regtest) {
            // No store context: the boolean cannot recover regtest, so the
            // read collapses to mainnet — never silently to testnet.
            expect(
              model.toEntity().network,
              swapNetworkForType(type, NetworkEnv.mainnet),
            );
          } else {
            expect(model.toEntity().network, network);
          }

          // With the store's context, regtest keeps its own origin.
          final fromContext = model.toEntity(environment: environment);
          expect(fromContext.network, network);
          expect(fromContext.network.env, environment);
        });
      }
    }
  });

  group('SwapModel.toEntity guards the persisted flag', () {
    final model = SwapModel.lnReceive(
      id: 'flag-swap',
      type: SwapType.lightningToBitcoin.name,
      status: SwapStatus.pending.name,
      isTestnet: true,
      keyIndex: 0,
      creationTime: 0,
      receiveWalletId: 'w',
      invoice: 'public-placeholder',
    );

    test('rejects a flag that contradicts a non-regtest context', () {
      expect(
        () => model.toEntity(environment: NetworkEnv.mainnet),
        throwsFormatException,
      );
    });

    test('regtest keeps its origin regardless of the stored flag', () {
      final swap = model.toEntity(environment: NetworkEnv.regtest);
      expect(swap.network, BitcoinNetwork.regtest);
      expect(swap.network.env, NetworkEnv.regtest);
    });

    test('without a context it falls back to the stored flag', () {
      expect(model.toEntity().network, BitcoinNetwork.testnet);
    });
  });
}

Swap _swap(SwapType type, Network network) {
  final created = DateTime.utc(2026);
  return switch (type) {
    SwapType.lightningToBitcoin || SwapType.lightningToLiquid => Swap.lnReceive(
      id: 'r-${type.name}',
      keyIndex: 0,
      type: type,
      status: SwapStatus.pending,
      network: network,
      creationTime: created,
      receiveWalletId: 'w',
      invoice: '',
    ),
    SwapType.bitcoinToLightning || SwapType.liquidToLightning => Swap.lnSend(
      id: 's-${type.name}',
      keyIndex: 0,
      type: type,
      status: SwapStatus.pending,
      network: network,
      creationTime: created,
      sendWalletId: 'w',
      invoice: '',
      paymentAddress: 'lockup-address',
      paymentAmount: 1000,
    ),
    SwapType.bitcoinToLiquid || SwapType.liquidToBitcoin => Swap.chain(
      id: 'c-${type.name}',
      keyIndex: 0,
      type: type,
      status: SwapStatus.pending,
      network: network,
      creationTime: created,
      sendWalletId: 'w',
      paymentAddress: 'lockup-address',
      paymentAmount: 1000,
      receiveWalletId: 'w2',
    ),
  };
}
