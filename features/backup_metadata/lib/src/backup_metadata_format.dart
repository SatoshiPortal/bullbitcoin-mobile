import 'package:backup_storage/backup_storage.dart';
import 'package:intl/intl.dart';

import 'package:backup_metadata_pages/backup_metadata_pages.dart';

String backupDestinationLabel(
  BackupMetadataLocalizations l10n,
  BackupDestination destination,
) => switch (destination) {
  BackupDestination.googleDrive => l10n.googleDrive,
  BackupDestination.iCloud => l10n.iCloud,
  BackupDestination.folder => l10n.customLocation,
};

/// Where the backups go, as the user knows it: a folder by its name when the
/// journal has one, otherwise the provider.
String backupPlaceLabel(
  BackupMetadataLocalizations l10n,
  BackupDestination destination,
  String? accountName,
) {
  final name = accountName?.trim();
  return destination == BackupDestination.folder &&
          name != null &&
          name.isNotEmpty
      ? name
      : backupDestinationLabel(l10n, destination);
}

/// A moment as the reader's locale writes it: the time alone for today, the
/// date and the time for any other day.
String formatBackupMoment(String locale, DateTime at, {DateTime? now}) {
  final local = at.toLocal();
  final today = (now ?? DateTime.now()).toLocal();
  final sameDay =
      local.year == today.year &&
      local.month == today.month &&
      local.day == today.day;
  return sameDay
      ? DateFormat.jm(locale).format(local)
      : DateFormat.yMMMd(locale).add_jm().format(local);
}
