import 'package:primitives/primitives.dart';

import '../backup_metadata_failure.dart';
import '../entities/drive_backup_creation.dart';
import '../repositories/drive_backup_repository.dart';
import 'run_backup_usecase.dart';

final class BackUpToDriveUsecase {
  final DriveBackupRepository _repository;
  final RunBackupUsecase _run;

  const BackUpToDriveUsecase(this._repository, this._run);

  Future<Result<DriveBackupPlan, BackupMetadataFailure>> inspect(
    String account,
  ) => _repository.inspectDriveBackup(account);

  Future<Result<DriveBackupCreation, BackupMetadataFailure>> execute(
    DriveBackupPlan plan, {
    required String writtenVaultAccount,
    required Future<void> Function() afterRun,
  }) async {
    if (plan.account != writtenVaultAccount) {
      return const Err(BackupMetadataStalePlanFailure());
    }
    final result = await _repository.configureDriveBackup(plan);
    if (result case Err(:final failure)) return Err(failure);
    final (:configured, :cause) =
        (result as Ok<DriveBackupConfiguration, BackupMetadataFailure>).value;
    if (configured == null) {
      return Ok(
        DriveBackupNotConfiguredForAccount(
          cause ?? const BackupMetadataUnexpectedFailure(),
        ),
      );
    }
    if (cause != null) {
      await afterRun();
      return Ok(DriveBackupConfiguredForRetry(cause));
    }
    return _run.executeForDrive(_repository, configured, afterRun: afterRun);
  }
}
