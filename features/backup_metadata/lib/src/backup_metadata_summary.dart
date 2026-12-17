import '../generated/l10n/backup_metadata_localizations.dart';
import 'domain/entities/backup_summary.dart';
import 'backup_metadata_format.dart';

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
