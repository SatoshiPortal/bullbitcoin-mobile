import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/viewer/atlas_sealed_backup_placeholder.dart';
import 'package:backups_pages/backups_pages.dart'
    show PhysicalBackupBar, PhysicalBackupInstructions, PhysicalBackupPage;
import 'package:material_ui/material_ui.dart';

class BackupPhysicalTestFrame extends StatelessWidget {
  const BackupPhysicalTestFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => PhysicalBackupPage(
      appBar: PhysicalBackupBar(onBack: () => AtlasLink.back(context)),
      body: const PhysicalBackupInstructions(
        lastTestTimestamp: '2026-11-25 16:30:00',
        sealedContent: AtlasSealedBackupPlaceholder(),
      ),
      showNext: true,
    ),
  );
}
