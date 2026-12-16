import 'package:backup_storage/backup_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart' show BackupSession;

import '../../data/backup_metadata_repository_impl.dart';
import '../backup_metadata_failure.dart';
import '../entities/drive_backup_creation.dart';
import '../repositories/drive_backup_repository.dart';
import 'run_backup_usecase.dart';

final class BackUpToFolderUsecase {
  final BackupMetadataRepositoryImpl _repository;
  final RunBackupUsecase _run;

  const BackUpToFolderUsecase(this._repository, this._run);

  Future<Result<DriveBackupPlan, BackupMetadataFailure>> inspect(
    FolderSelection folder, {
    BackupSession? provisioningSession,
  }) => _repository.inspectDriveBackup(
    folder.account.id,
    provisioningSession: provisioningSession,
    destination: BackupDestination.folder,
  );

  Future<Result<DriveBackupCreation, BackupMetadataFailure>> execute(
    DriveBackupPlan plan,
    FolderSelection folder, {
    required Future<void> Function() afterRun,
  }) async {
    final configured = await _repository.configureFolderBackup(plan, folder);
    if (configured case Err(:final failure)) return Err(failure);
    final result =
        (configured as Ok<DriveBackupConfiguration, BackupMetadataFailure>)
            .value;
    final cause = result.cause;
    final confirmed = result.configured;
    if (confirmed == null) {
      final failure = cause ?? const BackupMetadataUnexpectedFailure();
      return Ok(
        result.accountConfigured
            ? DriveBackupChangeNotApplied(failure)
            : DriveBackupNotConfiguredForAccount(failure),
      );
    }
    if (cause != null) {
      await afterRun();
      return Ok(DriveBackupConfiguredForRetry(cause));
    }
    return _run.executeForDrive(_repository, confirmed, afterRun: afterRun);
  }
}
