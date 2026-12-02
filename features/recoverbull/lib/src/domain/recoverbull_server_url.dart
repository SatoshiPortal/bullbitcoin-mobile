import 'package:primitives/primitives.dart';

/// The production key server. Kept in the package so shell configuration is
/// not able to accidentally drift from the protocol default.
const recoverBullDefaultServerUrl =
    'http://5m7enm5y77tdgmaf3d5xuwa5c7fjma7v5ljtwxu4q5jtq6b5utspmpyd.onion';

/// Validates the key-server URL accepted by RecoverBull.
///
/// Key-server traffic is intentionally restricted to HTTP onion endpoints:
/// the selected Tor route provides the privacy boundary. Loopback HTTP is
/// retained for local development and tests only. Endpoint configuration may
/// explicitly supply an HTTPS origin on [network] regtest; every other
/// environment, and an unknown network, keeps the onion-only rule. User-entered
/// URLs are validated without a network and therefore never gain that exception.
Uri validateRecoverBullServerUrl(
  Uri url, {
  bool allowLoopback = false,
  BitcoinNetwork? network,
}) {
  if (!isValidRecoverBullServerUrl(
    url,
    allowLoopback: allowLoopback,
    network: network,
  )) {
    throw ArgumentError.value(
      url,
      'url',
      'must be an HTTP onion endpoint, or HTTPS on regtest',
    );
  }
  return url;
}

/// Checks user input without converting an invalid URL into a programmer Error.
bool isValidRecoverBullServerUrl(
  Uri url, {
  bool allowLoopback = false,
  BitcoinNetwork? network,
}) {
  final host = url.host.toLowerCase();
  final isLoopback =
      host == 'localhost' || host == '127.0.0.1' || host == '::1';
  final validOnionHost =
      host.endsWith('.onion') || (allowLoopback && isLoopback);
  final validPort = !url.hasPort || (url.port >= 1 && url.port <= 65535);
  final validTransport = switch (url.scheme) {
    // Plain HTTP only reaches an onion service, or loopback for tests.
    'http' => validOnionHost,
    // Only the configured regtest endpoint resolver supplies this network.
    'https' => network == BitcoinNetwork.regtest,
    _ => false,
  };

  return !(url.userInfo.isNotEmpty ||
      url.hasQuery ||
      url.hasFragment ||
      host.isEmpty ||
      !validTransport ||
      !validPort);
}
