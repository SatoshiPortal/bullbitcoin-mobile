import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

import '../domain/exchange_environment.dart';

/// The exchange backend of [environment]. A regtest without an exchange is
/// refused, so it can never select another's.
ExchangeEnvironment exchangeEnvironmentOf(Environment environment) =>
    switch (environment) {
      Environment.mainnet => ExchangeEnvironment.mainnet,
      Environment.testnet => ExchangeEnvironment.testnet,
      Environment.regtest when exchangeNetworkAvailable(environment) =>
        ExchangeEnvironment.regtest,
      Environment.regtest => throw const UnsupportedEnvironmentException(),
    };

/// Exchange policy for the active environment; backend readiness is separate.
bool exchangeNetworkAvailable(Environment environment) =>
    NetworkCapabilities.supports(switch (environment) {
      Environment.mainnet => BitcoinNetwork.mainnet,
      Environment.testnet => BitcoinNetwork.testnet,
      Environment.regtest => BitcoinNetwork.regtest,
    }, NetworkCapability.exchange);
