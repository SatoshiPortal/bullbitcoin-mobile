import 'package:backup_storage/backup_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart' show BackupSession;

import '../../data/backup_metadata_repository_impl.dart';
import '../backup_metadata_failure.dart';
import '../entities/drive_backup_restore.dart';
import '../entities/drive_restore_scope.dart';
import 'restore_from_drive_usecase.dart';

final class RestoreFromFolderUsecase {
  final BackupMetadataRepositoryImpl _repository;
  final RestoreFromDriveUsecase _apply;

  const RestoreFromFolderUsecase(this._repository, this._apply);

  Future<
    Result<
      ({DriveBackupRestore? outcome, List<DriveRestoreMatch> copies}),
      BackupMetadataFailure
    >
  >
  execute({
    required FolderSelection folder,
    required Fingerprint recoveredParent,
    required BitcoinNetwork network,
    required BackupSession provisioningSession,
  }) async {
    final result = await _repository.findFolderRestoreCopies(
      folder: folder,
      recoveredParent: recoveredParent,
      network: network,
      provisioningSession: provisioningSession,
    );
    if (result case Err(:final failure)) return Err(failure);
    final copies =
        (result as Ok<List<DriveRestoreMatch>, BackupMetadataFailure>).value;
    if (copies.isEmpty) {
      return const Ok((outcome: DriveBackupNotFound(), copies: []));
    }
    final newest = copies.first;
    if (copies.length > 1 &&
        (copies.any((copy) => copy.backup.storedAt == null) ||
            newest.backup.storedAt == copies[1].backup.storedAt)) {
      return Ok((outcome: null, copies: copies));
    }
    final restored = await _apply.applyMatch(newest);
    return restored.map((outcome) => (outcome: outcome, copies: copies));
  }
}
