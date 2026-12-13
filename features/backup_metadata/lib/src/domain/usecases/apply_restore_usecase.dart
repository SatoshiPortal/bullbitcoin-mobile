import 'package:labels/backup.dart';
import 'package:primitives/primitives.dart';

import '../../data/backup_metadata_store.dart';
import '../backup_metadata_failure.dart';
import '../entities/discovered_backup.dart';
import '../entities/restore_report.dart';
import '../ports/backup_hashcover_source.dart';
import '../ports/backup_labels_port.dart';
import '../ports/backup_secrets_port.dart';

final class ApplyRestoreUsecase {
  final BackupLabelsPort _labels;
  final BackupSecretsPort _secrets;
  final BackupHashcoverSource? _hashcover;
  final BackupMetadataStore? _store;

  const ApplyRestoreUsecase(
    this._labels,
    this._secrets, {
    this._hashcover,
    this._store,
  });

  /// Applies the Secrets part, then the Labels part, each only while the
  /// session of the discovery is still the live one, checked immediately
  /// before each owner is asked. A write an owner already admitted completes
  /// in that owner's own transaction; Secrets rolls it back if the session
  /// ends before its commit. Both parts are
  /// idempotent, so an interruption between them is completed by running
  /// this again. Only when both fail is the result an error.
  Future<Result<RestoreReport, BackupMetadataFailure>> execute(
    DiscoveredBackup backup,
    MergePlan plan,
    MergeChoices choices,
  ) async {
    if (backup.group.ambiguous) {
      return const Err(BackupMetadataIncompatibleFailure());
    }
    if (!backup.scope.isCurrent) {
      return const Err(BackupMetadataScopeChangedFailure());
    }
    final secrets = await _secrets.restore(
      backup.scope,
      backup.group,
      backup.content,
    );
    if (!backup.scope.isCurrent) {
      return const Err(BackupMetadataScopeChangedFailure());
    }
    final labels = await _labels.apply(backup.scope, plan, choices);
    if (secrets is Err<SecretsRestoreReport, BackupMetadataFailure> &&
        labels is Err<ApplyReport, BackupMetadataFailure>) {
      return Err(secrets.failure);
    }
    if (backup.content.hashcover case final hashcover?
        when secrets is Ok && labels is Ok) {
      if (!backup.scope.isCurrent) {
        return const Err(BackupMetadataScopeChangedFailure());
      }
      await (_hashcover != null
          ? _hashcover.restore(backup.group.network, hashcover)
          : _store?.locked(
              (s) async => s.setPreservedHashcover(backup.group.id, hashcover),
              view: backup.scope.view,
            ));
    }
    return Ok(
      RestoreReport(
        excluded: backup.content.excluded,
        labels: labels is Ok<ApplyReport, BackupMetadataFailure>
            ? labels.value
            : null,
        labelsFailure: labels is Err<ApplyReport, BackupMetadataFailure>
            ? labels.failure
            : null,
        secrets: secrets is Ok<SecretsRestoreReport, BackupMetadataFailure>
            ? secrets.value
            : null,
        secretsFailure:
            secrets is Err<SecretsRestoreReport, BackupMetadataFailure>
            ? secrets.failure
            : null,
      ),
    );
  }
}
