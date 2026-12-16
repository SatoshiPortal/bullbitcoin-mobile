import 'electrum_server_network.dart';

import 'package:primitives/primitives.dart' show Failure;

/// Closed set of failures the Electrum owner surfaces across its
/// boundary (the repositories). Foreign errors — Drift/storage, connectivity,
/// domain-entity validation — are caught at the boundary, logged by safe category, and
/// mapped to one of these variants; optional safe diagnostics stay in
/// [Failure.logMessage] (logs only).
///
/// Pure Dart, no Flutter and no SDK types. A consuming feature lifts these into
/// its own `<Feature>Failure` for translation — core never reaches the UI
/// untranslated.
sealed class ElectrumFailure extends Failure {
  const ElectrumFailure([super.logMessage]);
}

/// Could not load the servers/settings from storage.
final class ElectrumLoadFailure extends ElectrumFailure {
  const ElectrumLoadFailure([super.logMessage]);
}

/// Persisting a server or settings failed (save / batchSave).
final class ElectrumSaveFailure extends ElectrumFailure {
  const ElectrumSaveFailure([super.logMessage]);
}

/// Deleting a server failed.
final class ElectrumDeleteFailure extends ElectrumFailure {
  const ElectrumDeleteFailure([super.logMessage]);
}

/// A server with the same url already exists.
final class ElectrumServerAlreadyExistsFailure extends ElectrumFailure {
  const ElectrumServerAlreadyExistsFailure([super.logMessage]);
}

/// The server's socket / protocol checks failed — it is unreachable.
final class ElectrumServerUnreachableFailure extends ElectrumFailure {
  const ElectrumServerUnreachableFailure([super.logMessage]);
}

enum ElectrumProbeFailureKind {
  onionRequiresTor,
  timeout,
  tls,
  notElectrum,
  wrongNetwork,
}

/// A connection failed the read-only, direct Electrum protocol check.
final class ElectrumProbeFailure extends ElectrumFailure {
  final ElectrumProbeFailureKind kind;

  const ElectrumProbeFailure(this.kind);
}

/// The configured external Tor proxy is unavailable, so a clearnet server
/// cannot be probed without violating the fail-closed routing policy.
final class ElectrumExternalTorProxyUnavailableFailure extends ElectrumFailure {
  const ElectrumExternalTorProxyUnavailableFailure([super.logMessage]);
}

/// stopGap is out of range. [value] is the offending value (sanitized).
final class ElectrumInvalidStopGapFailure extends ElectrumFailure {
  final int value;

  const ElectrumInvalidStopGapFailure(this.value, [super.logMessage]);
}

/// timeout is out of range. [value] is the offending value (sanitized).
final class ElectrumInvalidTimeoutFailure extends ElectrumFailure {
  final int value;

  const ElectrumInvalidTimeoutFailure(this.value, [super.logMessage]);
}

/// retry is out of range. [value] is the offending value (sanitized).
final class ElectrumInvalidRetryFailure extends ElectrumFailure {
  final int value;

  const ElectrumInvalidRetryFailure(this.value, [super.logMessage]);
}

/// Anything not otherwise modeled.
final class ElectrumUnexpectedFailure extends ElectrumFailure {
  const ElectrumUnexpectedFailure([super.logMessage]);
}

/// The SDK cannot serve this concrete network.
final class ElectrumUnsupportedNetworkFailure extends ElectrumFailure {
  const ElectrumUnsupportedNetworkFailure();
}

/// Foreground initialization has not completed, or headless data is incomplete.
final class ElectrumStorageNotReadyFailure extends ElectrumFailure {
  const ElectrumStorageNotReadyFailure();
}

/// The endpoint address, port or priority cannot be used.
final class ElectrumInvalidEndpointFailure extends ElectrumFailure {
  const ElectrumInvalidEndpointFailure();
}

/// The supplied ordering no longer matches the configured custom endpoints.
final class ElectrumInvalidOrderFailure extends ElectrumFailure {
  const ElectrumInvalidOrderFailure();
}

/// The active network has no configured transaction server.
final class ElectrumNoTransactionServersFailure extends ElectrumFailure {
  final ElectrumServerNetwork network;

  const ElectrumNoTransactionServersFailure(this.network);
}

/// The transaction lookup exhausted the active server set.
final class ElectrumTransactionFetchFailure extends ElectrumFailure {
  final String txid;

  const ElectrumTransactionFetchFailure(this.txid);
}
