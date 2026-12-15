import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_storage/backup_storage.dart' show FolderSelection;
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart' show BackupSession;

import '../entities/vault_context.dart';
import 'restore_drive_vault_data_usecase.dart';

final class RestoreFolderVaultDataUsecase {
  final Future<Result<FolderRestoreOutcome, BackupMetadataFailure>> Function({
    required FolderSelection folder,
    required Fingerprint recoveredParent,
    required BitcoinNetwork network,
    required BackupSession provisioningSession,
  })
  _restore;

  const RestoreFolderVaultDataUsecase(this._restore);

  factory RestoreFolderVaultDataUsecase.using(BackupMetadata data) =>
      RestoreFolderVaultDataUsecase(data.restoreFromFolder);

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
    final restored = await _restore(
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
