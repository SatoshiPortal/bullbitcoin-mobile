import 'package:backup_storage/backup_storage.dart' show BackupDestination;

import '../ports/backup_secrets_port.dart';

/// Exactly what the user is asked to confirm: the destination and the account
/// that were granted, the generation of the selection they replace and the
/// session it was shown in. Confirming it is valid only if all of it still
/// holds when the selection is written.
final class BackupConfirmation {
  final BackupDestination destination;

  /// As the storage names the account; shown on the confirmation only.
  final String account;

  /// The account's name when the storage has one (a folder's name): what the
  /// confirmation shows instead of the opaque identifier.
  final String? accountName;

  /// Identifies the unconfirmed choice behind this confirmation, when the
  /// user made one; null when an existing grant was reused. Confirming or
  /// declining acts on this choice only.
  final String? pick;
  final int generation;
  final BackupSessionRef session;

  /// Single-use: replaced by the next staging, dropped by a decline, spent by
  /// the confirmation.
  final String token;

  /// Exactly the groups shown.
  final Set<String> groups;

  const BackupConfirmation({
    required this.destination,
    required this.account,
    this.accountName,
    this.pick,
    required this.generation,
    required this.session,
    required this.token,
    required this.groups,
  });
}
