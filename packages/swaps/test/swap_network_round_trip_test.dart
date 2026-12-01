import 'package:primitives/primitives.dart';
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/data/models/swap_network.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:test/test.dart';

/// The persisted swap carries the chain-qualified network itself. These tests
/// pin both directions of that translation for every swap type on Bitcoin and
/// Liquid, including regtest, which must never collapse into another network.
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

          expect(
            model.network,
            network.persistenceCode,
            reason: 'persisted network for ${type.name} on ${environment.name}',
          );
          final roundTripped = model.toEntity();
          expect(roundTripped.network, network);
          expect(roundTripped.network.env, environment);
        });
      }
    }
  });

  group('SwapModel.toEntity parses the stored network strictly', () {
    test('an unknown persisted code is refused, never guessed', () {
      final model = _model(network: 'bitcoinMainnet');
      final tampered = model.copyWith(network: 'regtest');
      expect(tampered.toEntity, throwsFormatException);
    });

    test('a regtest row loads as regtest', () {
      final model = _model(
        network: BitcoinNetwork.regtest.persistenceCode,
        type: SwapType.lightningToBitcoin,
      );
      final swap = model.toEntity();
      expect(swap.network, BitcoinNetwork.regtest);
      expect(swap.network.env, NetworkEnv.regtest);
    });

    test('a testnet row loads as testnet', () {
      final model = _model(
        network: LiquidNetwork.testnet.persistenceCode,
        type: SwapType.lightningToLiquid,
      );
      expect(model.toEntity().network, LiquidNetwork.testnet);
    });
  });
}

SwapModel _model({
  required String network,
  SwapType type = SwapType.lightningToBitcoin,
}) => SwapModel.lnReceive(
  id: 'flag-swap',
  type: type.name,
  status: SwapStatus.pending.name,
  network: network,
  keyIndex: 0,
  creationTime: 0,
  receiveWalletId: 'w',
  invoice: 'public-placeholder',
);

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
