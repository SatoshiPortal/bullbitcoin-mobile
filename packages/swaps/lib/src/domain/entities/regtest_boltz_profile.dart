import 'package:primitives/primitives.dart';

import 'swap_server.dart';

/// Swap service roles for the explicitly selected regtest backend.
/// Stack selection and validation belong to the shared regtest profile.
final class RegtestBoltzProfile {
  final Uri api;

  /// The websocket base; the stream client appends its `/ws` route.
  final Uri webSocket;
  final Uri bitcoinExplorer;
  final Uri liquidExplorer;

  RegtestBoltzProfile._({
    required this.api,
    required this.webSocket,
    required this.bitcoinExplorer,
    required this.liquidExplorer,
  });

  factory RegtestBoltzProfile.of(RegtestProfile profile) =>
      RegtestBoltzProfile._(
        api: profile.boltzApi,
        webSocket: profile.boltzWebSocket,
        bitcoinExplorer: profile.esploraBitcoin,
        liquidExplorer: profile.esploraLiquid,
      );

  static RegtestBoltzProfile? forNetwork(
    NetworkEnv environment, {
    RegtestProfile? Function() resolveProfile =
        RegtestProfile.fromBuildEnvironment,
  }) {
    if (environment != NetworkEnv.regtest) return null;
    final profile = resolveProfile();
    return profile == null ? null : RegtestBoltzProfile.of(profile);
  }

  SwapServer get server => SwapServer.fromRegtestApi(api);
}
