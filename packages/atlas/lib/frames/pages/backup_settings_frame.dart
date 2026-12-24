import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:backups_pages/backups_pages.dart'
    show BackupMetadataSettingsRow, BackupPageStatus, BackupSettingsPage;
import 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show BackupMetadataLocalizations;
import 'package:material_ui/material_ui.dart';

class BackupSettingsFrame extends StatelessWidget {
  const BackupSettingsFrame({
    required this.entry,
    super.key,
    this.dataAvailable = true,
  });

  final AtlasEntry entry;
  final bool dataAvailable;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final copy = BackupMetadataLocalizations.of(context);
      return BackupSettingsPage(
        phrase: (
          status: BackupPageStatus.tested,
          onOpen: () => AtlasLink.open(context, 'backup-options'),
        ),
        vault: (
          status: BackupPageStatus.notTested,
          onOpen: () => AtlasLink.open(context, 'backup-encrypted-vault'),
        ),
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        onLabels: () => AtlasLink.open(context, 'tools-labels'),
        onTransactions: () => AtlasLink.open(context, 'activity-export'),
        metadata: dataAvailable
            ? BackupMetadataSettingsRow(
                status: copy.summaryEnabled,
                detail: copy.summaryDetails(copy.googleDrive, '4:43 PM'),
                onOpen: () => AtlasLink.open(context, 'backup-data-backup'),
              )
            : null,
      );
    },
  );
}
