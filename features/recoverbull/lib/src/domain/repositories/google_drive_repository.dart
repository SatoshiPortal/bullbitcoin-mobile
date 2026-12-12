import 'package:backup_storage/backup_storage.dart' show StorageAccount;
import 'package:primitives/primitives.dart';

import '../entities/drive_file_metadata.dart';
import '../entities/drive_vault_read_receipt.dart';
import '../entities/encrypted_vault.dart';
import '../recoverbull_failure.dart';

abstract interface class GoogleDriveRepository {
  Future<T> withDiscoverySession<T>(
    Future<T> Function(GoogleDriveDiscoverySession? session) action,
  );
  Future<Result<StorageAccount, RecoverBullFailure>> connect();
  Future<String?> connectSilently();
  Future<void> disconnect();
  Future<Result<List<DriveFileMetadata>, RecoverBullFailure>>
  fetchAllMetadata();
  Future<Result<DriveVaultReadReceipt, RecoverBullFailure>> fetchVault(
    DriveFileMetadata file,
  );
  Future<Result<String, RecoverBullFailure>> fetchRawFile(
    DriveFileMetadata file,
  );
  Future<Result<EncryptedVault, RecoverBullFailure>> fetchLatestVault();
  Future<Result<StorageAccount, RecoverBullFailure>> store(
    EncryptedVault vault, {
    StorageAccount? expectedAccount,
  });
  Future<Result<Null, RecoverBullFailure>> trash(DriveFileMetadata file);
}

abstract interface class GoogleDriveDiscoverySession {
  String get account;

  /// Holds the account while a short local reconciliation commits.
  /// The action must not call other Drive operations on this repository.
  Future<T> withCurrentAccount<T>(Future<T> Function() action);
  Future<List<DriveFileMetadata>> fetchAllMetadata();
  Future<String> fetchRawFile(String fileId);
}
