import 'package:backup_storage/backup_storage.dart'
    show BackupDestination, StorageAccount;
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart' show BackupSession;

import 'domain/backup_metadata_failure.dart';
import 'domain/entities/drive_backup_creation.dart';
import 'domain/entities/drive_backup_restore.dart';
import 'domain/repositories/drive_backup_repository.dart';
import 'domain/usecases/back_up_to_drive_usecase.dart';
import 'domain/usecases/restore_from_drive_usecase.dart';

/// A snapshot for consent, not a reservation or a storage grant.
final class DriveBackupOffer {
  final DriveBackupState state;
  final DriveBackupPlan _plan;
  final BackupMetadata _owner;

  const DriveBackupOffer._(this.state, this._plan, this._owner);
}

/// Account-bound data backup for an independently confirmed Drive vault.
final class BackupMetadata {
  final BackUpToDriveUsecase _drive;
  final RestoreFromDriveUsecase _restore;
  final Future<void> Function() _refreshSummary;

  @internal
  const BackupMetadata(this._drive, this._restore, this._refreshSummary);

  Future<Result<DriveBackupOffer, BackupMetadataFailure>> inspectDriveBackup(
    StorageAccount account,
  ) async => (await _drive.inspect(account.id)).map((plan) {
    final selection = plan.revision;
    final state = switch (selection.destination) {
      null => DriveBackupState.off,
      BackupDestination.googleDrive when selection.account == plan.account =>
        DriveBackupState.sameAccount,
      _ => DriveBackupState.elsewhere,
    };
    return DriveBackupOffer._(state, plan, this);
  });

  Future<Result<DriveBackupCreation, BackupMetadataFailure>> backUpToDrive(
    DriveBackupOffer offer, {
    required StorageAccount writtenVaultAccount,
  }) async {
    if (!identical(offer._owner, this)) {
      return const Err(BackupMetadataStalePlanFailure());
    }
    return _drive.execute(
      offer._plan,
      writtenVaultAccount: writtenVaultAccount.id,
      afterRun: _refreshSummary,
    );
  }

  /// Restores after the vault's wallet has been provisioned in the live view.
  Future<Result<DriveBackupRestore, BackupMetadataFailure>> restoreFromDrive({
    required StorageAccount readVaultAccount,
    required Fingerprint recoveredParent,
    required BitcoinNetwork network,
    required BackupSession provisioningSession,
  }) => _restore.execute(
    account: readVaultAccount.id,
    recoveredParent: recoveredParent,
    network: network,
    provisioningSession: provisioningSession,
  );
}
