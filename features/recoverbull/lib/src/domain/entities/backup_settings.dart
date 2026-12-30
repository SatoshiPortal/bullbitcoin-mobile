import 'package:primitives/primitives.dart';

import '../recoverbull_server_url.dart';

final class BackupSettings {
  final Uri server;

  /// The network whose key-server transport policy [server] is validated
  /// against. A regtest stack may publish it over HTTPS; null means the
  /// caller has no network identity, so the onion-only policy applies.
  final BitcoinNetwork? network;
  final bool permissionGranted;
  final bool monitoringEnabled;
  final int generation;
  final int permissionRevision;
  final bool serverEditable;

  BackupSettings({
    required Uri server,
    this.network,
    required this.permissionGranted,
    required this.monitoringEnabled,
    required this.generation,
    this.permissionRevision = 0,
    this.serverEditable = true,
  }) : server = validateRecoverBullServerUrl(server, network: network);

  /// Whether [server] is Bull Bitcoin's own: the default one, or on regtest
  /// the key server of Bull Bitcoin's regtest.
  bool get isDefaultServer =>
      server.toString() == recoverBullDefaultServerUrl ||
      (network == BitcoinNetwork.regtest &&
          RegtestProfile.isBehindLogin(server));

  bool sameGeneration(BackupSettings other) =>
      generation == other.generation &&
      permissionRevision == other.permissionRevision;
}

/// A successful legacy read. A failed read supplies no value and is retryable.
final class LegacyBackupSettings {
  final Uri server;
  final bool permissionGranted;

  LegacyBackupSettings({required Uri server, required this.permissionGranted})
    : server = validateRecoverBullServerUrl(server);
}
