import 'package:backup_storage/backup_storage.dart' show BackupDestination;
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart' show BackupSession;

import '../backup_metadata_failure.dart';
import '../entities/drive_backup_creation.dart';
import '../entities/drive_restore_scope.dart';
import '../ports/backup_secrets_port.dart';

typedef DriveBackupRevision = ({
  BackupDestination? destination,
  String? account,
  String lineage,
  int generation,
  Set<String> groups,
});

typedef DriveBackupPlan = ({
  BackupSessionRef session,
  String account,
  Set<String> eligible,

  /// Every group the inventory offered when the plan was made: the plan is
  /// stale when this changes, even if [eligible] is a narrower selection.
  Set<String> available,
  DriveBackupRevision revision,
});

extension DriveBackupPlanState on DriveBackupPlan {
  DriveBackupState get state => switch (revision.destination) {
    null => DriveBackupState.off,
    BackupDestination.googleDrive when revision.account == account =>
      DriveBackupState.sameAccount,
    _ => DriveBackupState.elsewhere,
  };
}

typedef DriveBackupConfiguration = ({
  DriveBackupPlan? configured,
  BackupMetadataFailure? cause,
  bool accountConfigured,
});

/// The journal's account-bound path, separate from interactive selection.
abstract interface class DriveBackupRepository {
  @useResult
  Future<Result<DriveBackupPlan, BackupMetadataFailure>> inspectDriveBackup(
    String account, {
    BackupSession? provisioningSession,
    BackupDestination destination,
  });

  @useResult
  Future<Result<DriveBackupConfiguration, BackupMetadataFailure>>
  configureDriveBackup(DriveBackupPlan plan);

  @useResult
  Future<Result<DriveBackupCreation, BackupMetadataFailure>> runForDrive(
    DriveBackupPlan configured,
  );

  @useResult
  Future<Result<DriveRestoreMatch?, BackupMetadataFailure>> findDriveRestore({
    required String account,
    required Fingerprint recoveredParent,
    required BitcoinNetwork network,
    required BackupSession provisioningSession,
  });
}
