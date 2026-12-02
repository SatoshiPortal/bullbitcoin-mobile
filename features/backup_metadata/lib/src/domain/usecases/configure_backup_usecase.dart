import 'package:backup_storage/backup_storage.dart' show BackupDestination;
import 'package:primitives/primitives.dart';

import '../backup_metadata_failure.dart';
import '../entities/backup_confirmation.dart';
import '../repositories/backup_metadata_repository.dart';

final class ConfigureBackupUsecase {
  final BackupMetadataRepository _repository;

  const ConfigureBackupUsecase(this._repository);

  Future<Result<void, BackupMetadataFailure>> execute({
    required BackupDestination? destination,
    required Set<String> groups,
    bool deleteOwnedFiles = false,
  }) => _repository.configure(
    destination: destination,
    groups: groups,
    deleteOwnedFiles: deleteOwnedFiles,
  );

  /// Grants the destination and returns what to confirm; selects nothing.
  /// [reselect] asks the user to choose again even when it is already granted.
  Future<Result<BackupConfirmation, BackupMetadataFailure>> stage(
    BackupDestination destination,
    Set<String> groups, {
    bool reselect = false,
  }) => _repository.stage(destination, groups, reselect: reselect);

  /// Binds the chosen wallets to a destination granted with none.
  Future<Result<BackupConfirmation, BackupMetadataFailure>> stageGroups(
    BackupConfirmation authorized,
    Set<String> groups,
  ) => _repository.stageGroups(authorized, groups);

  Future<Result<void, BackupMetadataFailure>> discardStaged(
    BackupConfirmation confirmation,
  ) => _repository.discardStaged(confirmation);

  /// Turns on for [groups] only if [confirmation] still holds.
  Future<Result<void, BackupMetadataFailure>> include(
    Set<String> groups,
    BackupConfirmation confirmation,
  ) => _repository.include(groups, confirmation);
}
