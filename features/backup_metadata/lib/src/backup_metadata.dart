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

enum FolderBackupState { off, sameFolder, elsewhere }

enum FolderBackupOutcome {
  verified,
  willRetry,
  notConfigured,
  changeNotApplied,
}

/// Consent for an exact instance of a folder selection and a journal revision.
final class FolderBackupOffer {
  final FolderSelection _folder;
  final DriveBackupPlan _plan;
  final BackupMetadata _owner;

  const FolderBackupOffer._(this._folder, this._plan, this._owner);

  bool isFor(FolderSelection folder) => identical(_folder, folder);

  BackupDestination? get previousDestination => _plan.revision.destination;

  FolderBackupState get state => switch (previousDestination) {
    null => FolderBackupState.off,
    BackupDestination.folder when _plan.revision.account == _plan.account =>
      FolderBackupState.sameFolder,
    _ => FolderBackupState.elsewhere,
  };
}

/// The authenticated copies from one live folder and provisioned wallet.
/// RecoverBull keeps the folder selection alive until its result is left.
final class FolderRestoreSource {
  final List<DiscoveredBackup> _copies;
  final _FolderCopyPage _page;

  const FolderRestoreSource._(this._copies, this._page);

  bool get hasCopies => _copies.isNotEmpty;
  bool get hasAlternatives => _copies.length > 1;

  /// The timestamp of the copy used when automatic restoration succeeded.
  DateTime? get latestCopyStoredAt => _copies.firstOrNull?.storedAt;
}

typedef FolderRestoreOutcome = ({
  DriveBackupRestore? outcome,
  FolderRestoreSource source,
});

/// Account-bound data backup for an independently confirmed Drive vault.
final class BackupMetadata {
  final BackUpToDriveUsecase _drive;
  final RestoreFromDriveUsecase _restore;
  final RestoreFromFolderUsecase _restoreFolder;
  final BackUpToFolderUsecase _folderBackup;
  final FolderBackupStorage? _folderStorage;
  final _FolderCopyPage _folderCopyPage;
  final GetBackupSummaryUsecase _summary;
  final Future<void> Function() _refreshSummary;

  const BackupMetadata._(
    this._drive,
    this._restore,
    this._folderBackup,
    this._restoreFolder,
    this._folderStorage,
    this._folderCopyPage,
    this._summary,
    this._refreshSummary,
  );

  /// Reads the current view's journal without connecting to a provider.
  Future<Result<BackupSummary, BackupMetadataFailure>> localSummary() =>
      _summary.execute();

  bool get offersFolderBackup => _folderStorage != null;

  Future<Result<FolderSelection, BackupMetadataFailure>> selectVaultFolder({
    required bool writable,
  }) async {
    final storage = _folderStorage;
    if (storage == null) {
      return const Err(BackupMetadataUnexpectedFailure());
    }
    return (await storage.selectVaultFolder(writable: writable))
        .mapErr(folderSelectionFailure);
  }

  @visibleForTesting
  static BackupMetadataFailure folderSelectionFailure(
    BackupStorageFailure failure,
  ) => switch (failure) {
    BackupStorageCancelledFailure() => const BackupMetadataCancelledFailure(),
    BackupStoragePermissionRevokedFailure() =>
      const BackupMetadataAccessLostFailure(),
    _ => const BackupMetadataUnexpectedFailure(),
  };

  /// With [provisioningSession], the offer belongs to a restore: it keeps a
  /// narrower selection of the same folder and fails once the session ends.
  Future<Result<FolderBackupOffer, BackupMetadataFailure>> inspectFolderBackup(
    FolderSelection folder, {
    BackupSession? provisioningSession,
  }) async {
    if (!folder.isCurrent) return const Err(BackupMetadataStalePlanFailure());
    final result = await _folderBackup.inspect(
      folder,
      provisioningSession: provisioningSession,
    );
    if (!folder.isCurrent) return const Err(BackupMetadataStalePlanFailure());
    return result.map((plan) => FolderBackupOffer._(folder, plan, this));
  }

  /// Lets a folder opened to read a vault hold the data backup, once the
  /// caller verified the vault it read there. Refused for a read-only grant, a
  /// foreign selection or a folder where nothing was read.
  Result<void, BackupMetadataFailure> promoteVerifiedFolderRead(
    FolderSelection folder,
  ) {
    final storage = _folderStorage;
    if (storage == null) return const Err(BackupMetadataUnexpectedFailure());
    return storage
        .promoteAfterVerifiedRead(folder)
        .mapErr((_) => const BackupMetadataUnexpectedFailure());
  }

  Future<Result<FolderBackupOutcome, BackupMetadataFailure>> backUpToFolder(
    FolderBackupOffer offer,
  ) async {
    if (!identical(offer._owner, this) ||
        !offer._folder.hasVerifiedVaultWrite) {
      return const Err(BackupMetadataStalePlanFailure());
    }
    return (await _folderBackup.execute(
      offer._plan,
      offer._folder,
      afterRun: _refreshSummary,
    )).map(
      (outcome) => switch (outcome) {
        DriveBackupCopiesVerified() => FolderBackupOutcome.verified,
        DriveBackupConfiguredForRetry() => FolderBackupOutcome.willRetry,
        DriveBackupNotConfiguredForAccount() =>
          FolderBackupOutcome.notConfigured,
        DriveBackupChangeNotApplied() => FolderBackupOutcome.changeNotApplied,
      },
    );
  }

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

  Future<Result<FolderRestoreOutcome, BackupMetadataFailure>>
  restoreFromFolder({
    required FolderSelection folder,
    required Fingerprint recoveredParent,
    required BitcoinNetwork network,
    required BackupSession provisioningSession,
  }) async =>
      (await _restoreFolder.execute(
        folder: folder,
        recoveredParent: recoveredParent,
        network: network,
        provisioningSession: provisioningSession,
      )).map(
        (result) => (
          outcome: result.outcome,
          source: FolderRestoreSource._(
            List.unmodifiable(result.copies.map((copy) => copy.backup)),
            _folderCopyPage,
          ),
        ),
      );
}
