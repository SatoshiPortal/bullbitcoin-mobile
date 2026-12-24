import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:backups_pages/backups_pages.dart'
    show BackupPageStatus, EncryptedVaultPage;
import 'package:material_ui/material_ui.dart';

class BackupEncryptedVaultFrame extends StatelessWidget {
  const BackupEncryptedVaultFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => EncryptedVaultPage(
      status: BackupPageStatus.notTested,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'backup-settings'),
      onStartBackup: () => AtlasLink.open(context, 'backup-recoverbull'),
      onTest: () => AtlasLink.open(context, 'backup-recoverbull'),
      onViewVaultKey: () => AtlasLink.open(context, 'backup-recoverbull'),
      onOpenSettings: () => AtlasLink.open(context, 'backup-recoverbull'),
    ),
  );
}
