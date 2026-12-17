import 'package:backup_storage/backup_storage.dart' show BackupDestination;
import 'package:primitives/primitives.dart';

import '../backup_metadata_failure.dart';
import '../ports/backup_secrets_port.dart';
import 'backup_content.dart';
import 'backup_inventory.dart';

final class DiscoveredBackup {
  final BackupGroup group;
  final BackupDestination destination;
  final DateTime? storedAt;

  /// What the storage calls the location the backup was found in: the name of
  /// the folder the user picked. Null when it has none.
  final String? locationName;
  final BackupContent content;
  final bool discoveryIncomplete;

  /// The session the discovery ran in; preview and apply refuse a backup
  /// once it is no longer current, even if the same view was reopened.
  final BackupSessionRef scope;
  final Future<Result<void, BackupMetadataFailure>> Function()? verifySource;
  final int unmatchedAccounts;

  const DiscoveredBackup({
    required this.group,
    required this.destination,
    required this.storedAt,
    this.locationName,
    required this.content,
    this.discoveryIncomplete = false,
    required this.scope,
    this.verifySource,
    this.unmatchedAccounts = 0,
  });
}
