import 'package:primitives/primitives.dart' show BitcoinNetwork, LiquidNetwork;

/// Exchange backends supported by the application, each with the chains its
/// orders settle on.
enum ExchangeEnvironment {
  mainnet(BitcoinNetwork.mainnet, LiquidNetwork.mainnet),
  testnet(BitcoinNetwork.testnet, LiquidNetwork.testnet),
  regtest(BitcoinNetwork.regtest, LiquidNetwork.regtest);

  final BitcoinNetwork bitcoin;
  final LiquidNetwork liquid;

  const ExchangeEnvironment(this.bitcoin, this.liquid);
}
