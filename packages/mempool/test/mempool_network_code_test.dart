import 'package:flutter_test/flutter_test.dart';
import 'package:mempool/src/data/mempool_network_code.dart';
import 'package:mempool/src/data/mempool_seeds.dart';
import 'package:primitives/primitives.dart';

void main() {
  test('every supported network round-trips through its stored code', () {
    const networks = <Network>[
      BitcoinNetwork.mainnet,
      BitcoinNetwork.testnet,
      LiquidNetwork.mainnet,
      LiquidNetwork.testnet,
    ];
    expect(
      MempoolNetworkCode.values.map((code) => code.network).toList(),
      networks,
    );
    for (final network in networks) {
      final code = MempoolNetworkCode.encode(network);
      expect(code, isNotNull, reason: '$network must have a stored code');
      expect(code!.network, network);
      expect(MempoolNetworkCode.tryFromCode(code.code), code);
    }
  });

  test('the stored code is chain-qualified, unlike Network.name', () {
    // Bitcoin and Liquid mainnet share Network.name ('mainnet'); a stored code
    // must not.
    expect(BitcoinNetwork.mainnet.name, LiquidNetwork.mainnet.name);
    final bitcoin = MempoolNetworkCode.encode(BitcoinNetwork.mainnet);
    final liquid = MempoolNetworkCode.encode(LiquidNetwork.mainnet);
    expect(bitcoin, isNotNull);
    expect(liquid, isNotNull);
    expect(bitcoin, isNot(liquid));
    expect(bitcoin!.code, isNot(liquid!.code));
  });

  test('a network without a public explorer has no stored code', () {
    for (final network in <Network>[
      BitcoinNetwork.signet,
      BitcoinNetwork.regtest,
      LiquidNetwork.regtest,
    ]) {
      expect(MempoolNetworkCode.encode(network), isNull);
    }
  });

  test('an unknown stored code decodes to null instead of guessing', () {
    expect(MempoolNetworkCode.tryFromCode('mainnet'), isNull);
    expect(MempoolNetworkCode.tryFromCode(''), isNull);
    expect(MempoolNetworkCode.tryFromCode('futureNetwork'), isNull);
  });

  test(
    'default seeds are ordered bitcoin mainnet, bitcoin testnet, liquid',
    () {
      expect(MempoolSeeds.defaultNetworks, [
        MempoolNetworkCode.bitcoinMainnet,
        MempoolNetworkCode.bitcoinTestnet,
        MempoolNetworkCode.liquidMainnet,
        MempoolNetworkCode.liquidTestnet,
      ]);
      expect(
        MempoolSeeds.orderedUrls(
          bitcoinMainnet: 'btc-main',
          bitcoinTestnet: 'btc-test',
          liquidMainnet: 'liq-main',
          liquidTestnet: 'liq-test',
        ),
        ['btc-main', 'btc-test', 'liq-main', 'liq-test'],
      );
    },
  );
}
