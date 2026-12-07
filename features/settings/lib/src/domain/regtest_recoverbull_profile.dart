import 'package:bull_tor/tor.dart';
import 'package:primitives/primitives.dart';

/// Key-server configuration, constructed only for a regtest runtime.
///
/// The fixture onion uses the stack's SOCKS proxy. An explicitly configured
/// key server uses embedded Tor, even on a build with a local host.
final class RegtestRecoverBullProfile {
  final Uri server;

  /// The local stack's external SOCKS proxy; null routes through embedded Tor.
  final TorProxyEndpoint? endpoint;

  const RegtestRecoverBullProfile._(this.server, this.endpoint);

  factory RegtestRecoverBullProfile(RegtestProfile profile) {
    final host = profile.host;
    return RegtestRecoverBullProfile._(
      profile.recoverBull,
      host != null && profile.recoverBullUsesLocalFixture
          ? TorProxyEndpoint(host: host, port: 59051)
          : null,
    );
  }
}
