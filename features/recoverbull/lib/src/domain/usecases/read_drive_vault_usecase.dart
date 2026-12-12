import 'package:primitives/primitives.dart';

import '../entities/drive_file_metadata.dart';
import '../entities/drive_vault_read_receipt.dart';
import '../recoverbull_failure.dart';
import '../repositories/google_drive_repository.dart';

final class ReadDriveVaultUsecase {
  final GoogleDriveRepository _drive;
  const ReadDriveVaultUsecase(this._drive);
  Future<Result<DriveVaultReadReceipt, RecoverBullFailure>> execute(
    DriveFileMetadata file,
  ) => _drive.fetchVault(file);
}
