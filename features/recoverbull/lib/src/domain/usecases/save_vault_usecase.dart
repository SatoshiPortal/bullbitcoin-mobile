import 'dart:convert';

import 'package:backup_storage/backup_storage.dart';
import 'package:file_system/file_system.dart';
import 'package:primitives/primitives.dart';

import '../../data/mappers/encrypted_vault_mapper.dart';
import '../entities/encrypted_vault.dart';
import '../entities/vault_provider.dart';
import '../recoverbull_failure.dart';
import '../repositories/google_drive_repository.dart';

final class SaveVaultUsecase {
  final FileSystem _files;
  final GoogleDriveRepository _drive;

  const SaveVaultUsecase(this._files, this._drive);

  Future<Result<StorageAccount?, RecoverBullFailure>> execute(
    EncryptedVault vault,
    VaultProvider provider, {
    StorageAccount? preparedAccount,
    FolderSelection? folder,
    String? folderSuffix,
  }) async {
    if (folder != null && folderSuffix != null) {
      final content = EncryptedVaultMapper.fromEntity(vault).toFile();
      final date = vault.createdAt.toIso8601String().substring(0, 10);
      return (await folder.writeVault(
        name: '${date}_${folderSuffix}_encrypted_vault.json',
        bytes: utf8.encode(content),
      )).map((_) => null).mapErr((_) => const VaultStorageFailure());
    }
    if (provider != VaultProvider.googleDrive) {
      final content = EncryptedVaultMapper.fromEntity(vault).toFile();
      return switch (await _files.save(
        filename: vault.filename,
        mimeType: 'application/json',
        bytes: utf8.encode(content),
      )) {
        Ok(value: true) => const Ok(null),
        Ok(value: false) => const Err(VaultCancelledFailure()),
        Err() => const Err(RecoverBullUnexpectedFailure()),
      };
    }
    if (preparedAccount != null) {
      return _drive.store(vault, expectedAccount: preparedAccount);
    }
    return switch (await _drive.connect()) {
      Err(:final failure) => Err(failure),
      Ok(:final value) => _drive.store(vault, expectedAccount: value),
    };
  }
}
