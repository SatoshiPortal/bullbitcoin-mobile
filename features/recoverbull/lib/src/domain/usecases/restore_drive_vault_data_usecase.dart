import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_storage/backup_storage.dart' show StorageAccount;
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart' show BackupSession;

import '../entities/vault_context.dart';

enum DriveVaultDataRestoreStatus {
  pending,
  restored,
  notFound,
  partial,
  failed,
  skipped,
  chooseCopy,
}

typedef DriveVaultDataRestore = ({
  DriveVaultDataRestoreStatus status,
  DriveRestoreCounts? counts,
});

final class RestoreDriveVaultDataUsecase {
  final Future<Result<DriveBackupRestore, BackupMetadataFailure>> Function({
    required StorageAccount readVaultAccount,
    required Fingerprint recoveredParent,
    required BitcoinNetwork network,
    required BackupSession? provisioningSession,
  })
  _restore;

  const RestoreDriveVaultDataUsecase(this._restore);

  Future<DriveVaultDataRestore> execute(
    StorageAccount account,
    VaultContext recovered,
  ) async => projectVaultDataRestore(
    await _restore(
      readVaultAccount: account,
      recoveredParent: recovered.fingerprint,
      network: recovered.network,
      provisioningSession: recovered.provisioningSession,
    ),
  );
}

DriveVaultDataRestore projectVaultDataRestore(
  Result<DriveBackupRestore, BackupMetadataFailure> result,
) => switch (result) {
  Ok(value: DriveBackupRestored(:final counts)) => (
    status: DriveVaultDataRestoreStatus.restored,
    counts: counts,
  ),
  Ok(value: DriveBackupNotFound()) => (
    status: DriveVaultDataRestoreStatus.notFound,
    counts: null,
  ),
  Ok(value: DriveBackupPartiallyRestored(:final counts)) => (
    status: DriveVaultDataRestoreStatus.partial,
    counts: counts,
  ),
  Err() => (status: DriveVaultDataRestoreStatus.failed, counts: null),
};
