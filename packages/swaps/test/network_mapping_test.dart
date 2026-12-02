import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, Network, NetworkEnv;
import 'package:swaps/src/data/models/boltz_network.dart';
import 'package:swaps/src/data/models/swap_master_key_model.dart';
import 'package:swaps/src/data/models/swap_network.dart';
import 'package:swaps/src/domain/entities/derived_swap_master_key.dart';
import 'package:swaps/src/domain/entities/swap.dart' show SwapType;
import 'package:swaps/src/util.dart' show SwapsException;
import 'package:test/test.dart';

void main() {
  group('swapNetwork', () {
    // The chain-typed Network replaces the old swaps-local enum: the
    // environment picks the env, the boolean picks the chain. These six
    // combinations are the whole contract.
    test('maps the three environments for both chains', () {
      for (final (environment, isLiquid, expected) in [
        (NetworkEnv.mainnet, false, BitcoinNetwork.mainnet),
        (NetworkEnv.mainnet, true, LiquidNetwork.mainnet),
        (NetworkEnv.testnet, false, BitcoinNetwork.testnet),
        (NetworkEnv.testnet, true, LiquidNetwork.testnet),
        (NetworkEnv.regtest, false, BitcoinNetwork.regtest),
        (NetworkEnv.regtest, true, LiquidNetwork.regtest),
      ]) {
        expect(
          swapNetwork(environment, isLiquid: isLiquid),
          expected,
          reason: '${environment.name}/${isLiquid ? 'liquid' : 'bitcoin'}',
        );
      }
    });

    test('refuses signet on both chains', () {
      for (final isLiquid in [false, true]) {
        expect(
          () => swapNetwork(NetworkEnv.signet, isLiquid: isLiquid),
          throwsA(
            isA<ArgumentError>().having(
              (error) => error.message,
              'message',
              'Unsupported swap network',
            ),
          ),
          reason: 'isLiquid=$isLiquid',
        );
      }
    });

    test('picks the chain from the swap type', () {
      const expected = <SwapType, Network>{
        SwapType.lightningToBitcoin: BitcoinNetwork.mainnet,
        SwapType.lightningToLiquid: LiquidNetwork.mainnet,
        SwapType.bitcoinToLightning: BitcoinNetwork.mainnet,
        SwapType.liquidToLightning: LiquidNetwork.mainnet,
        SwapType.bitcoinToLiquid: BitcoinNetwork.mainnet,
        SwapType.liquidToBitcoin: LiquidNetwork.mainnet,
      };
      for (final entry in expected.entries) {
        expect(
          swapNetworkForType(entry.key, NetworkEnv.mainnet),
          entry.value,
          reason: entry.key.name,
        );
      }
    });

    test(
      'keeps regtest on its own environment instead of collapsing to testnet',
      () {
        for (final type in SwapType.values) {
          final network = swapNetworkForType(type, NetworkEnv.regtest);
          expect(network.env, NetworkEnv.regtest, reason: type.name);
          expect(network.isMainnet, isFalse, reason: type.name);
        }
        expect(
          swapNetworkForType(SwapType.lightningToBitcoin, NetworkEnv.regtest),
          BitcoinNetwork.regtest,
        );
        expect(
          swapNetworkForType(SwapType.lightningToLiquid, NetworkEnv.regtest),
          LiquidNetwork.regtest,
        );
      },
    );
  });

  group('DerivedSwapMasterKey', () {
    DerivedSwapMasterKey key(NetworkEnv environment) => DerivedSwapMasterKey(
      walletFingerprint: '00000002',
      xprv: 'xprv',
      xpub: 'xpub',
      mnemonic: 'mnemonic',
      fingerprint: '00000001',
      environment: environment,
    );

    test('isTestnet answers only the testnet environment', () {
      // Regtest is neither mainnet nor testnet here, unlike the satoshifier Network getter where isTestnet is the complement of isMainnet.
      const expected = <NetworkEnv, bool>{
        NetworkEnv.mainnet: false,
        NetworkEnv.testnet: true,
        NetworkEnv.regtest: false,
        NetworkEnv.signet: false,
      };
      for (final environment in NetworkEnv.values) {
        expect(
          key(environment).isTestnet,
          expected[environment],
          reason: environment.name,
        );
      }
    });
  });

  group('SwapMasterKeyModel JSON', () {
    SwapMasterKeyModel key(String network) => SwapMasterKeyModel(
      xprv: 'xprv',
      xpub: 'xpub',
      network: network,
      mnemonic: 'mnemonic',
      fingerprint: '00000001',
    );

    test('stores the environment name, not the chain-typed enum name', () {
      for (final environment in [
        NetworkEnv.mainnet,
        NetworkEnv.testnet,
        NetworkEnv.regtest,
      ]) {
        final stored = SwapMasterKeyModel.fromDerived(
          DerivedSwapMasterKey(
            walletFingerprint: '00000002',
            xprv: 'xprv',
            xpub: 'xpub',
            mnemonic: 'mnemonic',
            fingerprint: '00000001',
            environment: environment,
          ),
        );
        expect(stored.network, environment.name);
        expect(stored.toJson()['network'], environment.name);
        expect(
          SwapMasterKeyModel.fromJson(stored.toJson()).network,
          environment.name,
        );
      }
    });

    test('derives a signet key it cannot read back', () {
      // Nothing rejects signet at derivation time: fromDerived persists the environment name verbatim, so a signet key is stored and only fails when a reader asks for its BoltzNetwork.
      // The guard lives in swapNetwork and BoltzNetwork.fromEnvironment, not here.
      final stored = SwapMasterKeyModel.fromDerived(
        DerivedSwapMasterKey(
          walletFingerprint: '00000002',
          xprv: 'xprv',
          xpub: 'xpub',
          mnemonic: 'mnemonic',
          fingerprint: '00000001',
          environment: NetworkEnv.signet,
        ),
      );
      expect(stored.network, 'signet');
      expect(stored.toJson()['network'], 'signet');
      expect(() => stored.boltzNetwork, throwsFormatException);
      expect(() => stored.toBoltz(), throwsFormatException);
    });

    test('maps the stored tag onto BoltzNetwork', () {
      expect(key('mainnet').boltzNetwork, BoltzNetwork.mainnet);
      expect(key('testnet').boltzNetwork, BoltzNetwork.testnet);
      expect(key('regtest').boltzNetwork, BoltzNetwork.regtest);
    });

    test('refuses a tag that names no environment', () {
      for (final rejected in ['signet', 'bitcoinMainnet', '']) {
        // Frozen on purpose: an unknown tag raises FormatException, and a
        // per-chain tag such as bitcoinMainnet is not an environment name.
        expect(
          () => key(rejected).boltzNetwork,
          throwsFormatException,
          reason: rejected,
        );
      }
    });

    test('refuses a key whose tag disagrees with the engine environment', () {
      expect(
        () => key('testnet').requireEnvironment(NetworkEnv.regtest),
        throwsA(isA<SwapsException>()),
      );
      expect(
        key('testnet').requireEnvironment(NetworkEnv.testnet).network,
        'testnet',
      );
    });
  });
}
