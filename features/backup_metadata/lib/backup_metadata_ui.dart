/// Presentation API for the host router and its adapters.
library;

export 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show BackupMetadataLocalizations, lookupBackupMetadataLocalizations;

export 'src/backup_metadata_localizations_delegate.dart';
export 'src/backup_metadata_feature.dart'
    show FolderCopyPreviewOutcome, chooseAnotherFolderCopy;
export 'src/backup_metadata_restore_prompt.dart';
export 'src/backup_metadata_summary.dart' show backupSummaryRow;
