import 'package:primitives/primitives.dart';

import 'entities/regtest_boltz_profile.dart';
import 'entities/swap_failure.dart';
import 'entities/swap_server.dart';

/// Resolves the same provider endpoints for foreground swaps and headless claims.
/// A Regtest installation must never connect to a public fallback.
Future<({SwapServer server, RegtestBoltzProfile? profile})>
resolveBoltzEndpoints(
  NetworkEnv environment, {
  required Future<SwapServer> Function({required bool isTestnet}) readServer,
  required RegtestProfile? Function() resolveRegtestProfile,
}) async {
  final bitcoin = BitcoinNetwork.fromName(environment.name);
  if (!NetworkCapabilities.supports(bitcoin, NetworkCapability.swaps)) {
    throw const SwapsUnsupportedNetworkFailure();
  }
  if (environment == NetworkEnv.regtest) {
    final profile = RegtestBoltzProfile.forNetwork(
      environment,
      resolveProfile: resolveRegtestProfile,
    );
    if (profile == null) throw const SwapsUnsupportedNetworkFailure();
    return (server: profile.server, profile: profile);
  }
  final isTestnet = environment == NetworkEnv.testnet;
  final server = await readServer(isTestnet: isTestnet);
  return (server: server.forEnvironment(isTestnet: isTestnet), profile: null);
}
