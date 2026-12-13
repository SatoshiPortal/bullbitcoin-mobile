import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:primitives/primitives.dart';

import '../recoverbull_failure.dart';
import 'back_up_drive_vault_data_usecase.dart' show DriveVaultDataBackup;

final class BackUpFolderVaultDataUsecase {
  final BackupMetadata _data;

  const BackUpFolderVaultDataUsecase(this._data);

  Future<BackupDestination?> localDestination() async =>
      (await _data.localSummary()).fold(
        (summary) => summary.destination,
        (_) => null,
      );

  Future<Result<FolderSelection, RecoverBullFailure>> select({
    required bool writable,
  }) async => (await _data.selectVaultFolder(writable: writable)).mapErr(
    (failure) => failure is BackupStorageCancelledFailure
        ? const VaultCancelledFailure()
        : const VaultStorageFailure(),
  );

  Future<FolderBackupOffer?> inspect(FolderSelection folder) async =>
      (await _data.inspectFolderBackup(folder))
          .fold((offer) => offer, (_) => null);

  Future<DriveVaultDataBackup> execute(FolderBackupOffer offer) async =>
      (await _data.backUpToFolder(offer)).fold(
        (outcome) => switch (outcome) {
          FolderBackupOutcome.verified => DriveVaultDataBackup.verified,
          FolderBackupOutcome.willRetry => DriveVaultDataBackup.willRetry,
          FolderBackupOutcome.notConfigured =>
            DriveVaultDataBackup.notConfigured,
          FolderBackupOutcome.changeNotApplied =>
            DriveVaultDataBackup.changeNotApplied,
        },
        (_) => DriveVaultDataBackup.unknown,
      );
}
