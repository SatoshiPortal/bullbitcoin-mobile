import 'package:electrum/src/domain/ports/electrum_tor_session_port.dart';
import 'package:electrum/src/domain/electrum_server_network.dart';
import 'package:electrum/src/domain/value_objects/electrum_server_url.dart';
import 'package:electrum/src/domain/errors/electrum_fallback_exception.dart';
import 'package:bull_tor/tor.dart';

final class ElectrumTorSessionAdapter implements ElectrumTorSessionPort {
  final Tor Function() _tor;

  const ElectrumTorSessionAdapter(this._tor);

  @override
  Future<ElectrumTorRoute?> open({
    required ElectrumServerNetwork network,
    required String serverUrl,
    required bool isCustom,
    required bool externalProxyEnabled,
    required int externalProxyPort,
  }) async {
    if (network.isLiquid) return null;

    if (!isCustom || !ElectrumServerUrl(serverUrl).isOnion) return null;

    if (externalProxyEnabled) {
      final TorProxyEndpoint endpoint;
      try {
        endpoint = TorProxyEndpoint(host: '127.0.0.1', port: externalProxyPort);
      } on ArgumentError {
        throw OnionServerWithoutTorException(serverUrl);
      }
      return switch (await _tor().external.verify(endpoint)) {
        TorReady(:final route) => ElectrumTorRoute(route.endpoint, () async {}),
        TorUnavailable() => throw OnionServerWithoutTorException(serverUrl),
        _ => throw OnionServerWithoutTorException(serverUrl),
      };
    }

    final session = await _tor().embedded.sessions.open();
    return ElectrumTorRoute(session.endpoint, session.close);
  }
}

/// No backend or provider is reachable in this mode. Refuse rather than
/// letting a Tor-only configuration fall through to the normal socket path.
final class RefusingElectrumTorSessionAdapter
    implements ElectrumTorSessionPort {
  const RefusingElectrumTorSessionAdapter();

  @override
  Future<ElectrumTorRoute?> open({
    required ElectrumServerNetwork network,
    required String serverUrl,
    required bool isCustom,
    required bool externalProxyEnabled,
    required int externalProxyPort,
  }) async {
    if (ElectrumServerUrl(serverUrl).isOnion) {
      throw OnionServerWithoutTorException(serverUrl);
    }
    if (externalProxyEnabled) {
      throw ClearnetServerWithoutConfiguredTorException(serverUrl);
    }
    return null;
  }
}
