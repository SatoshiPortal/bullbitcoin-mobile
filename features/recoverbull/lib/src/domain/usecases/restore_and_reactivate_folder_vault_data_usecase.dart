import 'package:backup_storage/backup_storage.dart' show FolderSelection;
import 'package:backup_metadata/backup_metadata.dart' show FolderRestoreSource;

import '../entities/vault_context.dart';
import 'back_up_drive_vault_data_usecase.dart';
import 'back_up_folder_vault_data_usecase.dart';
import 'restore_drive_vault_data_usecase.dart';

/// What restoring the data of a folder reports.
typedef FolderDataRestore =
    Future<({DriveVaultDataRestore notice, FolderRestoreSource? source})>
    Function(FolderSelection folder, VaultContext recovered);

typedef FolderVaultDataOutcome = ({
  DriveVaultDataRestore restore,
  FolderRestoreSource? source,
  DriveVaultDataBackup? backup,
});

/// Restores the data of a vault recovered from a folder, then turns the data
/// backup on in that same folder. It runs to its end whatever happens to the
/// screen that started it.
final class RestoreAndReactivateFolderVaultDataUsecase {
  final FolderDataRestore _restore;
  final BackUpFolderVaultDataUsecase? _backup;
  final bool Function() _available;

  const RestoreAndReactivateFolderVaultDataUsecase(
    this._restore,
    this._backup,
    this._available,
  );

  /// [onRestored] reports the restore as soon as it ends, before the backup.
  Future<FolderVaultDataOutcome> execute(
    FolderSelection folder,
    VaultContext recovered, {
    required void Function(
      DriveVaultDataRestore notice,
      FolderRestoreSource? source,
    )
    onRestored,
    required void Function() onReactivating,
  }) async {
    final restored = await _restore(folder, recovered);
    onRestored(restored.notice, restored.source);
    final backup = _backup;
    if (backup == null) {
      return (restore: restored.notice, source: restored.source, backup: null);
    }
    switch (restored.notice.status) {
      case DriveVaultDataRestoreStatus.restored ||
          DriveVaultDataRestoreStatus.notFound:
        if (!_available() || !folder.isCurrent) {
          return (
            restore: restored.notice,
            source: restored.source,
            backup: null,
          );
        }
        onReactivating();
        return (
          restore: restored.notice,
          source: restored.source,
          backup: await backup.reactivate(
            folder,
            recovered.provisioningSession,
          ),
        );
      case DriveVaultDataRestoreStatus.partial:
        return (
          restore: restored.notice,
          source: restored.source,
          backup: DriveVaultDataBackup.notConfigured,
        );
      case DriveVaultDataRestoreStatus.pending ||
          DriveVaultDataRestoreStatus.failed ||
          DriveVaultDataRestoreStatus.skipped ||
          DriveVaultDataRestoreStatus.chooseCopy:
        return (
          restore: restored.notice,
          source: restored.source,
          backup: null,
        );
    }
  }
}
