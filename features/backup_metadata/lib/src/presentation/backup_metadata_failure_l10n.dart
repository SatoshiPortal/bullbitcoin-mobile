import 'package:flutter/widgets.dart';

import 'package:backup_metadata_pages/backup_metadata_pages.dart';

import '../domain/backup_metadata_failure.dart';

extension BackupMetadataFailureL10n on BackupMetadataFailure {
  String toTranslated(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    return switch (this) {
      BackupMetadataNotReadyFailure() => l10n.failureNotReady,
      BackupMetadataBusyFailure() => l10n.failureBusy,
      BackupMetadataStalePlanFailure() => l10n.failureStalePlan,
      BackupMetadataTooLargeFailure() => l10n.failureTooLarge,
      BackupMetadataScopeChangedFailure() => l10n.failureScopeChanged,
      BackupMetadataIncompatibleFailure() => l10n.failureIncompatible,
      BackupMetadataAccountChangedFailure() => l10n.failureAccountChanged,
      BackupMetadataAccessLostFailure() => l10n.failureAccessLost,
      BackupMetadataPickInProgressFailure() => l10n.failurePickBusy,
      BackupMetadataCancelledFailure() => l10n.failureCancelled,
      BackupMetadataScanIncompleteFailure() => l10n.scanIncomplete,
      BackupMetadataUnexpectedFailure() => l10n.failureUnexpected,
    };
  }
}
