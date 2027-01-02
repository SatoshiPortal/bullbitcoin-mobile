import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show LiquidNetwork;
import 'package:satoshifier/satoshifier.dart';

void main() {
  test('Liquid regtest retains its identity and carries no real value', () {
    final network = Network.fromLiquidNetwork(LiquidNetwork.regtest);
    expect(network, Network.liquidRegtest);
    expect(network.isLiquid, isTrue);
    expect(network.isBitcoin, isFalse);
    expect(network.isMainnet, isFalse);
    expect(network.isTestnet, isTrue);
    expect(network, isNot(Network.liquidTestnet));
  });
}
