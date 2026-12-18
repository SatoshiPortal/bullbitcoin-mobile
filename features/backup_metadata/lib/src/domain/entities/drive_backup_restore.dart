import '../backup_metadata_failure.dart';

sealed class DriveBackupRestore {
  const DriveBackupRestore();
}

final class DriveBackupNotFound extends DriveBackupRestore {
  const DriveBackupNotFound();
}

final class DriveBackupRestored extends DriveBackupRestore {
  final DriveRestoreCounts counts;

  const DriveBackupRestored(this.counts);
}

final class DriveBackupPartiallyRestored extends DriveBackupRestore {
  final DriveRestoreCounts counts;
  final int unmatchedCount;
  final BackupMetadataFailure? cause;

  const DriveBackupPartiallyRestored(
    this.counts,
    this.unmatchedCount, {
    this.cause,
  });
}

final class DriveRestoreCounts {
  final int labels;
  final int walletNames;
  final int walletBirthdays;
  final int derivations;

  const DriveRestoreCounts({
    required this.labels,
    required this.walletNames,
    required this.walletBirthdays,
    required this.derivations,
  });
}
