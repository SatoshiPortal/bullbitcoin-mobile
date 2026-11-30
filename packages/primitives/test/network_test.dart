import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

void main() {
  group('NetworkEnv', () {
    test('has exactly four environments, mainnet first and regtest last', () {
      expect(NetworkEnv.values.map((env) => env.name).toList(), [
        'mainnet',
        'testnet',
        'signet',
        'regtest',
      ]);
    });
  });

  group('BitcoinNetwork', () {
    // The enum name is the persisted name: the Ark funding journal stores it and reads it back with `BitcoinNetwork.tryFromName`, and the SP backend config keeps it in JSON, so these exact strings are the contract.
    // The order below is not load-bearing anywhere; it is pinned only so that a reordering shows up in review.
    test('persists one name per environment', () {
      expect(BitcoinNetwork.values.map((network) => network.name).toList(), [
        'mainnet',
        'testnet',
        'signet',
        'regtest',
      ]);
    });

    test('carries the matching environment and is mainnet only on mainnet', () {
      const expected = <BitcoinNetwork, NetworkEnv>{
        BitcoinNetwork.mainnet: NetworkEnv.mainnet,
        BitcoinNetwork.testnet: NetworkEnv.testnet,
        BitcoinNetwork.signet: NetworkEnv.signet,
        BitcoinNetwork.regtest: NetworkEnv.regtest,
      };
      for (final network in BitcoinNetwork.values) {
        expect(network.env, expected[network], reason: network.name);
        expect(
          network.isMainnet,
          network.env == NetworkEnv.mainnet,
          reason: network.name,
        );
      }
    });

    test('uses BIP44 coin type 0 on mainnet and 1 on every test family', () {
      expect(BitcoinNetwork.mainnet.coinType, 0);
      expect(BitcoinNetwork.testnet.coinType, 1);
      expect(BitcoinNetwork.signet.coinType, 1);
      expect(BitcoinNetwork.regtest.coinType, 1);
      for (final network in BitcoinNetwork.values) {
        expect(
          network.coinType,
          network.isMainnet ? 0 : 1,
          reason: network.name,
        );
      }
    });

    test('fromName accepts every persisted name and nothing else', () {
      for (final network in BitcoinNetwork.values) {
        expect(BitcoinNetwork.fromName(network.name), network);
      }
      for (final rejected in ['', 'signet ', 'Mainnet', 'bitcoinMainnet']) {
        expect(
          () => BitcoinNetwork.fromName(rejected),
          throwsA(
            isA<ArgumentError>().having(
              (error) => error.message,
              'message',
              'unknown BitcoinNetwork',
            ),
          ),
          reason: rejected,
        );
      }
    });

    test('tryFromName returns null instead of throwing', () {
      for (final network in BitcoinNetwork.values) {
        expect(BitcoinNetwork.tryFromName(network.name), network);
      }
      expect(BitcoinNetwork.tryFromName('Mainnet'), isNull);
      expect(BitcoinNetwork.tryFromName(''), isNull);
    });
  });

  group('LiquidNetwork', () {
    test('persists one name per environment and has no signet', () {
      expect(LiquidNetwork.values.map((network) => network.name).toList(), [
        'mainnet',
        'testnet',
        'regtest',
      ]);
      expect(LiquidNetwork.tryFromName('signet'), isNull);
      expect(() => LiquidNetwork.fromName('signet'), throwsArgumentError);
    });

    test('carries the matching environment and is mainnet only on mainnet', () {
      const expected = <LiquidNetwork, NetworkEnv>{
        LiquidNetwork.mainnet: NetworkEnv.mainnet,
        LiquidNetwork.testnet: NetworkEnv.testnet,
        LiquidNetwork.regtest: NetworkEnv.regtest,
      };
      for (final network in LiquidNetwork.values) {
        expect(network.env, expected[network], reason: network.name);
        expect(
          network.isMainnet,
          network.env == NetworkEnv.mainnet,
          reason: network.name,
        );
      }
    });

    test(
      'uses SLIP-44 coin type 1776 on mainnet and 1 on test environments',
      () {
        expect(LiquidNetwork.mainnet.coinType, 1776);
        expect(LiquidNetwork.testnet.coinType, 1);
        expect(LiquidNetwork.regtest.coinType, 1);
        for (final network in LiquidNetwork.values) {
          expect(
            network.coinType,
            network.isMainnet ? 1776 : 1,
            reason: network.name,
          );
        }
      },
    );

    test('fromName accepts every persisted name and nothing else', () {
      for (final network in LiquidNetwork.values) {
        expect(LiquidNetwork.fromName(network.name), network);
      }
      expect(
        () => LiquidNetwork.fromName('liquidSignet'),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            'unknown LiquidNetwork',
          ),
        ),
      );
    });
  });

  group('Network persistence code', () {
    const expectedCodes = <Network, String>{
      BitcoinNetwork.mainnet: 'bitcoinMainnet',
      BitcoinNetwork.testnet: 'bitcoinTestnet',
      BitcoinNetwork.signet: 'bitcoinSignet',
      BitcoinNetwork.regtest: 'bitcoinRegtest',
      LiquidNetwork.mainnet: 'liquidMainnet',
      LiquidNetwork.testnet: 'liquidTestnet',
      LiquidNetwork.regtest: 'liquidRegtest',
    };
    final allNetworks = <Network>[
      ...BitcoinNetwork.values,
      ...LiquidNetwork.values,
    ];

    test('covers every network exactly once', () {
      expect(allNetworks.toSet(), hasLength(allNetworks.length));
      expect(expectedCodes.keys.toSet(), allNetworks.toSet());
    });

    test('maps each network to its exact chain-qualified code', () {
      for (final network in allNetworks) {
        expect(network.persistenceCode, expectedCodes[network]);
      }
    });

    test('codes are unique', () {
      final codes = allNetworks.map((network) => network.persistenceCode);
      expect(codes.toSet(), hasLength(allNetworks.length));
    });

    test('tryNetworkFromPersistenceCode round-trips every code', () {
      for (final network in allNetworks) {
        expect(
          tryNetworkFromPersistenceCode(network.persistenceCode),
          network,
          reason: network.persistenceCode,
        );
      }
      for (final entry in expectedCodes.entries) {
        expect(tryNetworkFromPersistenceCode(entry.value), entry.key);
      }
    });

    test('rejects bare environment names', () {
      for (final bare in ['mainnet', 'testnet', 'signet', 'regtest']) {
        expect(tryNetworkFromPersistenceCode(bare), isNull, reason: bare);
      }
    });

    test('rejects incorrect casing', () {
      for (final rejected in [
        'BitcoinMainnet',
        'bitcoinmainnet',
        'BITCOINMAINNET',
        'liquidMainNet',
        'LiquidTestnet',
      ]) {
        expect(
          tryNetworkFromPersistenceCode(rejected),
          isNull,
          reason: rejected,
        );
      }
    });

    test('rejects surrounding or embedded whitespace', () {
      for (final rejected in [
        ' bitcoinMainnet',
        'bitcoinMainnet ',
        ' bitcoinMainnet ',
        'bitcoin Mainnet',
        'bitcoinMainnet\n',
        '\tliquidRegtest',
      ]) {
        expect(
          tryNetworkFromPersistenceCode(rejected),
          isNull,
          reason: rejected,
        );
      }
    });

    test('rejects the empty string', () {
      expect(tryNetworkFromPersistenceCode(''), isNull);
    });

    test('rejects liquidSignet, which Liquid does not support', () {
      expect(tryNetworkFromPersistenceCode('liquidSignet'), isNull);
    });

    test('rejects unknown codes without guessing', () {
      for (final unknown in [
        'dogecoinMainnet',
        'bitcoin',
        'liquid',
        'bitcoinMainnetV2',
        'network:bitcoinMainnet',
      ]) {
        expect(tryNetworkFromPersistenceCode(unknown), isNull, reason: unknown);
      }
    });
  });

  test('the sealed Network base exposes env, isMainnet and coinType', () {
    // A caller holding the sealed type crosses the chain without knowing it.
    const networks = <Network>[
      BitcoinNetwork.signet,
      BitcoinNetwork.regtest,
      LiquidNetwork.mainnet,
      LiquidNetwork.regtest,
    ];
    expect(networks.map((network) => network.env).toList(), [
      NetworkEnv.signet,
      NetworkEnv.regtest,
      NetworkEnv.mainnet,
      NetworkEnv.regtest,
    ]);
    expect(networks.map((network) => network.isMainnet).toList(), [
      false,
      false,
      true,
      false,
    ]);
    expect(networks.map((network) => network.coinType).toList(), [
      1,
      1,
      1776,
      1,
    ]);
  });
}
