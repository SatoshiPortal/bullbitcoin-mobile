import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart' show BackupSession;

/// The default wallet selected before an asynchronous backup operation.
final class VaultContext {
  final Fingerprint fingerprint;
  final BitcoinNetwork network;
  final bool hasPassphrase;
  final BackupSession? provisioningSession;

  const VaultContext({
    required this.fingerprint,
    required this.network,
    this.hasPassphrase = false,
    this.provisioningSession,
  });

  bool matches(VaultContext other) =>
      fingerprint == other.fingerprint && network == other.network;
}
