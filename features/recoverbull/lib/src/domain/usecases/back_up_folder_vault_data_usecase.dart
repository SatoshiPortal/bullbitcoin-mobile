import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:primitives/primitives.dart';

import '../recoverbull_failure.dart';
import 'back_up_drive_vault_data_usecase.dart' show DriveVaultDataBackup;

typedef FolderVaultDataOffer = ({
  FolderSelection folder,
  FolderBackupState state,
  BackupDestination? previousDestination,
  Future<DriveVaultDataBackup> Function() save,
});

final class BackUpFolderVaultDataUsecase {
  final Future<BackupDestination?> Function() localDestination;
  final Future<Result<FolderSelection, RecoverBullFailure>> Function({
    required bool writable,
  })
  select;
  final Future<FolderVaultDataOffer?> Function(FolderSelection) inspect;

  const BackUpFolderVaultDataUsecase(
    this.localDestination,
    this.select,
    this.inspect,
  );

  factory BackUpFolderVaultDataUsecase.using(BackupMetadata data) =>
      BackUpFolderVaultDataUsecase(
        () async => (await data.localSummary()).fold(
          (summary) => summary.destination,
          (_) => null,
        ),
        ({required writable}) async =>
            (await data.selectVaultFolder(writable: writable)).mapErr(
              (failure) => failure is BackupMetadataCancelledFailure
                  ? const VaultCancelledFailure()
                  : const VaultStorageFailure(),
            ),
        (folder) async => (await data.inspectFolderBackup(folder)).fold(
          (offer) => (
            folder: folder,
            state: offer.state,
            previousDestination: offer.previousDestination,
            save: () => _save(data, offer),
          ),
          (_) => null,
        ),
      );

  Future<DriveVaultDataBackup> execute(FolderVaultDataOffer offer) =>
      offer.save();

  static Future<DriveVaultDataBackup> _save(
    BackupMetadata data,
    FolderBackupOffer offer,
  ) async => (await data.backUpToFolder(offer)).fold(
    (outcome) => switch (outcome) {
      FolderBackupOutcome.verified => DriveVaultDataBackup.verified,
      FolderBackupOutcome.willRetry => DriveVaultDataBackup.willRetry,
      FolderBackupOutcome.notConfigured => DriveVaultDataBackup.notConfigured,
      FolderBackupOutcome.changeNotApplied =>
        DriveVaultDataBackup.changeNotApplied,
    },
    (_) => DriveVaultDataBackup.unknown,
  );
}
