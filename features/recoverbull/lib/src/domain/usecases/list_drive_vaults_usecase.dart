import 'package:primitives/primitives.dart';

import '../entities/drive_file_metadata.dart';
import '../recoverbull_failure.dart';
import '../repositories/google_drive_repository.dart';

final class ListDriveVaultsUsecase {
  final GoogleDriveRepository _drive;
  const ListDriveVaultsUsecase(this._drive);
  Future<Result<List<DriveFileMetadata>, RecoverBullFailure>> execute({
    required bool interactive,
  }) => _drive.fetchAllMetadata(interactive: interactive);
}
