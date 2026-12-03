import '../../generated/l10n/backup_metadata_localizations.dart';
import '../domain/entities/backup_summary.dart';
import 'backup_metadata_format.dart';

/// The entry's status line: off, or on with where the backups go and the last
/// durable backup.
String backupSummaryLabel(
  BackupMetadataLocalizations l10n,
  BackupSummary summary,
  String locale,
) {
  final destination = summary.destination;
  if (!summary.enabled || destination == null) return l10n.off;
  final place = backupPlaceLabel(l10n, destination, summary.accountName);
  final at = summary.lastDurableBackup;
  if (at == null) return l10n.summaryOnNoBackup(place);
  return l10n.summaryOn(place, formatBackupMoment(locale, at));
}
