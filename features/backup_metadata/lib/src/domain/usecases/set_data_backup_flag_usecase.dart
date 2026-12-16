import 'package:primitives/primitives.dart';

import '../../data/data_backup_flag_repository.dart';
import '../backup_metadata_failure.dart';

final class SetDataBackupFlagUsecase {
  final DataBackupFlagRepository _repository;

  const SetDataBackupFlagUsecase(this._repository);

  Future<Result<void, BackupMetadataFailure>> execute(bool enabled) =>
      _repository.write(enabled);
}
