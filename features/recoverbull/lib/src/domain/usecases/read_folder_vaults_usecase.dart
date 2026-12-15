import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:backup_storage/backup_storage.dart';
import 'package:primitives/primitives.dart';

import '../../data/mappers/encrypted_vault_mapper.dart';
import '../entities/encrypted_vault.dart';
import '../recoverbull_failure.dart';

final class ReadFolderVaultsUsecase {
  const ReadFolderVaultsUsecase();

  Future<Result<List<EncryptedVault>, RecoverBullFailure>> execute(
    FolderSelection folder,
  ) async {
    final listed = await folder.listVaults();
    if (listed is! Ok<StorageListing, BackupStorageFailure> ||
        listed.value.truncated) {
      return const Err(VaultStorageFailure());
    }
    // Only the newest candidates are read; older files cannot displace them.
    final candidates = listed.value.objects.toList()
      ..sort((left, right) {
        final leftDate = left.modifiedAt;
        final rightDate = right.modifiedAt;
        if (leftDate == null || rightDate == null) {
          if (leftDate != rightDate) return leftDate == null ? 1 : -1;
        } else {
          final date = rightDate.compareTo(leftDate);
          if (date != 0) return date;
        }
        return right.name.compareTo(left.name);
      });
    var remaining = 16 * 1024 * 1024;
    final vaults = <String, EncryptedVault>{};
    for (final object in candidates.take(32)) {
      if (remaining == 0) return const Err(VaultStorageFailure());
      final bytes = await folder.read(
        object,
        maxBytes: min(remaining, FolderSelection.maxVaultBytes),
      );
      if (bytes is! Ok<Uint8List, BackupStorageFailure>) {
        return const Err(VaultStorageFailure());
      }
      remaining -= bytes.value.length;
      try {
        final vault = EncryptedVaultMapper.parse(utf8.decode(bytes.value));
        final existing = vaults[vault.id];
        if (existing == null || vault.createdAt.isAfter(existing.createdAt)) {
          vaults[vault.id] = vault;
        }
      } on FormatException {
        continue;
      } on ArgumentError {
        continue;
      }
    }
    if (!folder.isCurrent) return const Err(VaultCancelledFailure());
    if (vaults.isEmpty && candidates.isNotEmpty) {
      return const Err(VaultInvalidFailure());
    }
    return Ok(
      List.unmodifiable(
        vaults.values.toList()..sort((left, right) {
          final date = right.createdAt.compareTo(left.createdAt);
          return date == 0 ? left.id.compareTo(right.id) : date;
        }),
      ),
    );
  }
}
