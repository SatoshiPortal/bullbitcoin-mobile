import 'package:flutter/foundation.dart';
import 'package:primitives/primitives.dart';

import 'package:backup_metadata_pages/backup_metadata_pages.dart';

import 'domain/backup_metadata_failure.dart';
import 'domain/entities/backup_summary.dart';
import 'backup_metadata_format.dart';

final class BackupMetadataEntrySummary extends ValueNotifier<BackupSummary?> {
  final Future<Result<BackupSummary, BackupMetadataFailure>> Function() _read;
  bool _disposed = false;

  BackupMetadataEntrySummary(this._read) : super(null);

  Future<void> refresh() async {
    if (_disposed) return;
    final result = await _read();
    if (_disposed) return;
    if (result case Ok(value: final confirmed)) value = confirmed;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// The status and separate destination details for the Backup settings row.
({String status, String? detail}) backupSummaryRow(
  BackupMetadataLocalizations l10n,
  BackupSummary summary,
  String locale,
) {
  final destination = summary.destination;
  if (!summary.enabled || destination == null) {
    return (status: l10n.off, detail: null);
  }
  final place = backupPlaceLabel(l10n, destination, summary.accountName);
  final at = summary.lastDurableBackup;
  return (
    status: l10n.summaryEnabled,
    detail: at == null
        ? l10n.summaryDetailsNoBackup(place)
        : l10n.summaryDetails(place, formatBackupMoment(locale, at)),
  );
}
