import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_storage/backup_storage.dart' show FolderSelection;
import 'package:primitives/primitives.dart';

import '../entities/vault_context.dart';
import 'restore_drive_vault_data_usecase.dart';

final class RestoreFolderVaultDataUsecase {
  final BackupMetadata _data;

  const RestoreFolderVaultDataUsecase(this._data);

  Future<({DriveVaultDataRestore notice, FolderRestoreSource? source})> execute(
    FolderSelection folder,
    VaultContext context,
  ) async {
    final session = context.provisioningSession;
    if (session == null) {
      return (
        notice: (status: DriveVaultDataRestoreStatus.skipped, counts: null),
        source: null,
      );
    }
    final restored = await _data.restoreFromFolder(
      folder: folder,
      recoveredParent: context.fingerprint,
      network: context.network,
      provisioningSession: session,
    );
    return restored.fold(
      (result) => (
        notice: switch (result.outcome) {
          final outcome? => projectVaultDataRestore(Ok(outcome)),
          null => (
            status: DriveVaultDataRestoreStatus.chooseCopy,
            counts: null,
          ),
        },
        source: result.source,
      ),
      (failure) =>
          (notice: projectVaultDataRestore(Err(failure)), source: null),
    );
  }
}
