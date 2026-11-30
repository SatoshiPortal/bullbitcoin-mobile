import 'package:backup_storage/backup_storage.dart' show BackupDestination;

/// What the journal says without touching any storage.
final class BackupSummary {
  /// A destination and at least one group are selected in the active view.
  final bool enabled;

  /// Where the backups go; null while the feature is off.
  final BackupDestination? destination;
  final DateTime? lastDurableBackup;

  /// The folder's or account's display name, when the journal has one.
  final String? accountName;

  const BackupSummary({
    required this.enabled,
    this.destination,
    this.lastDurableBackup,
    this.accountName,
  });

  static const off = BackupSummary(enabled: false);
}
