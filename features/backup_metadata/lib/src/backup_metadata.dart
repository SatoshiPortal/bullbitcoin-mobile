part of 'backup_metadata_feature.dart';

/// A snapshot for consent, not a reservation or a storage grant.
final class DriveBackupOffer {
  final DriveBackupState state;
  final DriveBackupPlan _plan;
  final BackupMetadata _owner;

  const DriveBackupOffer._(this.state, this._plan, this._owner);

  bool get isDifferentDriveAccount =>
      state == DriveBackupState.elsewhere &&
      _plan.revision.destination == BackupDestination.googleDrive;
}

/// Account-bound data backup for an independently confirmed Drive vault.
final class BackupMetadata {
  final BackUpToDriveUsecase _drive;
  final RestoreFromDriveUsecase _restore;
  final GetBackupSummaryUsecase _summary;
  final Future<void> Function() _refreshSummary;

  const BackupMetadata._(
    this._drive,
    this._restore,
    this._summary,
    this._refreshSummary,
  );

  /// Reads the current view's journal without connecting to a provider.
  Future<Result<BackupSummary, BackupMetadataFailure>> localSummary() =>
      _summary.execute();

  /// With [provisioningSession], the plan belongs to that restore: it keeps a
  /// narrower selection of the same account and fails once the session ends.
  Future<Result<DriveBackupOffer, BackupMetadataFailure>> inspectDriveBackup(
    StorageAccount account, {
    BackupSession? provisioningSession,
  }) async => (await _drive.inspect(
    account.id,
    provisioningSession: provisioningSession,
  )).map((plan) => DriveBackupOffer._(plan.state, plan, this));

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
