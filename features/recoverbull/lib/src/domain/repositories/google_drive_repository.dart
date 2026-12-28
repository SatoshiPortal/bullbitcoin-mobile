import 'package:backup_storage/backup_storage.dart' show StorageAccount;
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../entities/drive_file_metadata.dart';
import '../entities/drive_vault_read_receipt.dart';
import '../entities/encrypted_vault.dart';
import '../recoverbull_failure.dart';

abstract interface class GoogleDriveRepository {
  Future<Result<StorageAccount, RecoverBullFailure>> connect();
  Future<void> disconnect();

  /// Interactive listing may choose an account; silent listing never prompts.
  @useResult
  Future<Result<List<DriveFileMetadata>, RecoverBullFailure>> fetchAllMetadata({
    required bool interactive,
  });
  Future<Result<DriveVaultReadReceipt, RecoverBullFailure>> fetchVault(
    DriveFileMetadata file,
  );
  Future<Result<String, RecoverBullFailure>> fetchRawFile(
    DriveFileMetadata file,
  );
  Future<Result<StorageAccount, RecoverBullFailure>> store(
    EncryptedVault vault, {
    StorageAccount? expectedAccount,
  });
  Future<Result<Null, RecoverBullFailure>> trash(DriveFileMetadata file);
}
