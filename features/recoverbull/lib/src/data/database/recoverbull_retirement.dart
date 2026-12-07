import 'dart:io';

import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:primitives/primitives.dart';

import 'recoverbull_cutover.dart';
import 'wallet_backup_import.dart';

/// Retirement proof for the wallet-backup projection.
///
/// The one owner copies the retired wallet columns and records a secondary
/// receipt in its own store. The legacy file may go only once that receipt
/// exists; a missing store or receipt refuses. There is no keychain entry to
/// delete.
final class RecoverBullRetirement implements LegacyRetirementParticipant {
  final RecoverBullCutover owner;

  const RecoverBullRetirement({required this.owner});

  @override
  String get ownerId => 'recoverbull';

  @override
  Future<Result<void, LegacyImportFailure>> verifyRetirable(
    ExclusiveAdmission admission, {
    required OwnerOrigin origin,
    required LegacySource source,
  }) async {
    try {
      final stat = await owner.file.stat();
      if (stat.type == FileSystemEntityType.notFound) {
        // No owner store to read: the proof is unavailable, not disproved.
        return const Err(LegacyImportUnavailable());
      }
      if (stat.type != FileSystemEntityType.file) {
        return const Err(LegacyImportVerificationFailed());
      }
    } on FileSystemException {
      return const Err(LegacyImportUnavailable());
    }
    switch (await hasWalletBackupReceipt(
      cutover: owner,
      admission: admission,
    )) {
      case Ok(value: true):
        return const Ok(null);
      case Ok():
        return const Err(LegacyImportVerificationFailed());
      case Err(:final failure):
        return Err(failure);
    }
  }
}
