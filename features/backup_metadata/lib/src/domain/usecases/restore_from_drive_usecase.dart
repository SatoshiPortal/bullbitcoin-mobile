import 'package:labels/backup.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart' show BackupSession;

import '../backup_metadata_failure.dart';
import '../entities/drive_backup_restore.dart';
import '../entities/drive_restore_scope.dart';
import '../ports/backup_labels_port.dart';
import '../ports/backup_secrets_port.dart';
import '../repositories/drive_backup_repository.dart';

final class RestoreFromDriveUsecase {
  final DriveBackupRepository _repository;
  final BackupLabelsPort _labels;
  final BackupSecretsPort _secrets;

  const RestoreFromDriveUsecase(this._repository, this._labels, this._secrets);

  Future<Result<DriveBackupRestore, BackupMetadataFailure>> execute({
    required String account,
    required Fingerprint recoveredParent,
    required BitcoinNetwork network,
    required BackupSession provisioningSession,
  }) async {
    final searched = await _repository.findDriveRestore(
      account: account,
      recoveredParent: recoveredParent,
      network: network,
      provisioningSession: provisioningSession,
    );
    if (searched case Err(:final failure)) return Err(failure);
    final match =
        (searched as Ok<DriveRestoreMatch?, BackupMetadataFailure>).value;
    if (match == null) return const Ok(DriveBackupNotFound());
    try {
      return await applyMatch(match);
    } finally {
      await match.close();
    }
  }

  Future<Result<DriveBackupRestore, BackupMetadataFailure>> applyMatch(
    DriveRestoreMatch match,
  ) async {
    final (:backup, :scope, :unmatchedAccounts, close: _) = match;
    if (scope.failure case final failure?) return Err(failure);
    final preview = await _labels.preview(
      scope,
      backup.group,
      backup.content.labels,
    );
    if (scope.failure case final failure?) return Err(failure);
    if (preview case Err(:final failure)) return Err(failure);
    final plan = (preview as Ok<MergePlan, BackupMetadataFailure>).value;
    final secrets = await _secrets.restore(scope, backup.group, backup.content);
    final secretReport = secrets.fold((report) => report, (_) => null);
    var cause = scope.failure ?? secretReport?.interruption;
    ApplyReport? labelsReport;
    if (cause == null) {
      final labels = await _labels.apply(
        scope,
        plan,
        MergeChoices({
          for (final conflict in plan.conflicts)
            conflict: ConflictResolution.useBackup,
        }, replaceConflictingLabels: true),
      );
      labelsReport = labels.fold((report) => report, (_) => null);
      cause = scope.failure ?? labels.fold((_) => null, (failure) => failure);
    }
    cause ??= secrets.fold((_) => null, (failure) => failure);
    if (secretReport == null && labelsReport == null) {
      return Err(cause ?? const BackupMetadataUnexpectedFailure());
    }
    if (backup.content.labels.skippedCount > 0 ||
        backup.content.excluded > 0 ||
        (secretReport?.derivationsRefused ?? false) ||
        (labelsReport?.labelsRejected.isNotEmpty ?? false) ||
        (labelsReport?.freezes.values.any(
              (outcome) => outcome != FreezeOutcome.applied,
            ) ??
            false)) {
      cause ??= const BackupMetadataIncompatibleFailure();
    }
    final counts = DriveRestoreCounts(
      labels: labelsReport?.labelsApplied ?? 0,
      walletNames: secretReport?.walletLabelsApplied ?? 0,
      walletBirthdays: secretReport?.walletBirthdaysApplied ?? 0,
      derivations:
          (secretReport?.derivationsAdded ?? 0) +
          (secretReport?.derivationsUpdated ?? 0),
    );
    final unmatched = unmatchedAccounts + (secretReport?.walletsUnmatched ?? 0);
    return Ok(
      unmatched > 0 || cause != null
          ? DriveBackupPartiallyRestored(counts, unmatched, cause: cause)
          : DriveBackupRestored(counts),
    );
  }
}
