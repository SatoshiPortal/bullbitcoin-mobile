import '../backup_metadata_failure.dart';

enum DriveBackupState { off, sameAccount, elsewhere }

sealed class DriveBackupCreation {
  const DriveBackupCreation();
}

final class DriveBackupCopiesVerified extends DriveBackupCreation {
  const DriveBackupCopiesVerified();
}

final class DriveBackupConfiguredForRetry extends DriveBackupCreation {
  final BackupMetadataFailure cause;

  const DriveBackupConfiguredForRetry(this.cause);
}

final class DriveBackupNotConfiguredForAccount extends DriveBackupCreation {
  final BackupMetadataFailure cause;

  const DriveBackupNotConfiguredForAccount(this.cause);
}

/// Consent expired or an update failed before replacing a saved selection.
final class DriveBackupChangeNotApplied extends DriveBackupCreation {
  final BackupMetadataFailure cause;

  const DriveBackupChangeNotApplied(this.cause);
}
