import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

/// Exchange policy for the active environment; backend readiness is separate.
bool exchangeNetworkAvailable(Environment environment) =>
    NetworkCapabilities.supports(switch (environment) {
      Environment.mainnet => BitcoinNetwork.mainnet,
      Environment.testnet => BitcoinNetwork.testnet,
      Environment.regtest => BitcoinNetwork.regtest,
    }, NetworkCapability.exchange);
