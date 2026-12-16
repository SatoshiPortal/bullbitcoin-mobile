import 'package:backup_storage/backup_storage.dart' show StorageAccount;

import '../entities/vault_context.dart';
import 'back_up_drive_vault_data_usecase.dart';
import 'restore_drive_vault_data_usecase.dart';

typedef DriveVaultDataOutcome = ({
  DriveVaultDataRestore restore,
  DriveVaultDataBackup? backup,
});

/// Restores the data of a recovered vault, then turns the data backup on in
/// the same account. It runs to its end whatever happens to the screen that
/// started it, so a restore is never left without its reactivation result.
final class RestoreAndReactivateDriveVaultDataUsecase {
  final RestoreDriveVaultDataUsecase _restore;
  final BackUpDriveVaultDataUsecase? _backup;
  final bool Function() _available;

  const RestoreAndReactivateDriveVaultDataUsecase(
    this._restore,
    this._backup,
    this._available,
  );

  /// [onRestored] reports the restore as soon as it ends, before the backup.
  Future<DriveVaultDataOutcome> execute(
    StorageAccount account,
    VaultContext recovered, {
    required void Function(DriveVaultDataRestore) onRestored,
    required void Function() onReactivating,
  }) async {
    final restored = await _restore.execute(account, recovered);
    onRestored(restored);
    final backup = _backup;
    if (backup == null) return (restore: restored, backup: null);
    switch (restored.status) {
      case DriveVaultDataRestoreStatus.restored ||
          DriveVaultDataRestoreStatus.notFound:
        // The user asked for both: an absent copy still leaves the backup on.
        if (!_available()) return (restore: restored, backup: null);
        onReactivating();
        return (
          restore: restored,
          backup: await backup.reactivate(
            account,
            recovered.provisioningSession,
          ),
        );
      case DriveVaultDataRestoreStatus.partial:
        // A copy of an incomplete state would become the newest and hide its
        // source: the user turns the backup on after checking the result.
        return (restore: restored, backup: DriveVaultDataBackup.notConfigured);
      case DriveVaultDataRestoreStatus.pending ||
          DriveVaultDataRestoreStatus.failed ||
          DriveVaultDataRestoreStatus.skipped ||
          // Only a folder restore asks for a copy; a Drive one never does.
          DriveVaultDataRestoreStatus.chooseCopy:
        return (restore: restored, backup: null);
    }
  }
}
