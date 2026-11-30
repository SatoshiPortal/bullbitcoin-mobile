/// The network environment, orthogonal to the chain.
enum NetworkEnv { mainnet, testnet, signet, regtest }

/// A chain and its environment. Operations shared by both chains accept this type.
sealed class Network {
  const Network();

  NetworkEnv get env;
  bool get isMainnet;
  int get coinType;
}

/// The selected network is not supported by a legacy protocol or SDK.
final class UnsupportedNetworkException implements Exception {
  const UnsupportedNetworkException();
}

/// A Bitcoin network. The chain is the type; [env] is the environment.
enum BitcoinNetwork implements Network {
  mainnet(NetworkEnv.mainnet),
  testnet(NetworkEnv.testnet),
  signet(NetworkEnv.signet),
  regtest(NetworkEnv.regtest);

  @override
  final NetworkEnv env;

  const BitcoinNetwork(this.env);

  @override
  bool get isMainnet => env == NetworkEnv.mainnet;

  /// BIP44 coin type: 0 on mainnet, 1 for every test environment.
  @override
  int get coinType => isMainnet ? 0 : 1;

  factory BitcoinNetwork.fromName(String name) => values.firstWhere(
    (network) => network.name == name,
    orElse: () =>
        throw ArgumentError.value(name, 'name', 'unknown BitcoinNetwork'),
  );

  /// Non-throwing parse for untrusted or persisted input.
  static BitcoinNetwork? tryFromName(String name) {
    for (final network in values) {
      if (network.name == name) return network;
    }
    return null;
  }
}

/// A Liquid network. Liquid has no signet, so there is no such value.
enum LiquidNetwork implements Network {
  mainnet(NetworkEnv.mainnet),
  testnet(NetworkEnv.testnet),
  regtest(NetworkEnv.regtest);

  @override
  final NetworkEnv env;

  const LiquidNetwork(this.env);

  @override
  bool get isMainnet => env == NetworkEnv.mainnet;

  /// SLIP-44 coin type: 1776 on mainnet, 1 for test environments.
  @override
  int get coinType => isMainnet ? 1776 : 1;

  factory LiquidNetwork.fromName(String name) => values.firstWhere(
    (network) => network.name == name,
    orElse: () =>
        throw ArgumentError.value(name, 'name', 'unknown LiquidNetwork'),
  );

  /// Non-throwing parse for untrusted or persisted input.
  static LiquidNetwork? tryFromName(String name) {
    for (final network in values) {
      if (network.name == name) return network;
    }
    return null;
  }
}

/// Chain-qualified persistence identity for a [Network].
///
/// These codes are a stable storage contract, independent of the Dart enum
/// names and their order. Unlike [BitcoinNetwork.fromName] and
/// [LiquidNetwork.fromName], a code identifies both the chain and the
/// environment, so a persisted value never depends on the field that holds
/// it. Mainnet codes are unambiguous across chains; Liquid has no signet and
/// therefore no `liquidSignet` code.
extension NetworkPersistenceCode on Network {
  /// The stable storage code for this network.
  ///
  /// The switch has no default branch: a new [Network] implementation is a
  /// compile error until it declares its code.
  String get persistenceCode => switch (this) {
    BitcoinNetwork.mainnet => 'bitcoinMainnet',
    BitcoinNetwork.testnet => 'bitcoinTestnet',
    BitcoinNetwork.signet => 'bitcoinSignet',
    BitcoinNetwork.regtest => 'bitcoinRegtest',
    LiquidNetwork.mainnet => 'liquidMainnet',
    LiquidNetwork.testnet => 'liquidTestnet',
    LiquidNetwork.regtest => 'liquidRegtest',
  };
}

/// Resolves a chain-qualified persistence code to its [Network].
///
/// The lookup is exact and case-sensitive: only the seven codes produced by
/// [NetworkPersistenceCode.persistenceCode] are accepted. A bare environment
/// name, a differently-cased or padded value, `liquidSignet`, and any unknown
/// code return `null`; this function never guesses a chain or an environment.
Network? tryNetworkFromPersistenceCode(String code) => switch (code) {
  'bitcoinMainnet' => BitcoinNetwork.mainnet,
  'bitcoinTestnet' => BitcoinNetwork.testnet,
  'bitcoinSignet' => BitcoinNetwork.signet,
  'bitcoinRegtest' => BitcoinNetwork.regtest,
  'liquidMainnet' => LiquidNetwork.mainnet,
  'liquidTestnet' => LiquidNetwork.testnet,
  'liquidRegtest' => LiquidNetwork.regtest,
  _ => null,
};
