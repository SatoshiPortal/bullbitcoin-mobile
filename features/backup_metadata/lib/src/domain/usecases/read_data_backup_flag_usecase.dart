import 'package:primitives/primitives.dart';

import '../../data/data_backup_flag_repository.dart';
import '../backup_metadata_failure.dart';

final class ReadDataBackupFlagUsecase {
  final DataBackupFlagRepository _repository;

  const ReadDataBackupFlagUsecase(this._repository);

  Future<Result<bool, BackupMetadataFailure>> execute() => _repository.read();
}
