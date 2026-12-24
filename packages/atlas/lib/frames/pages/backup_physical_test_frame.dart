import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:backups_pages/backups_pages.dart' show PhysicalBackupPage;
import 'package:material_ui/material_ui.dart';

class BackupPhysicalTestFrame extends StatelessWidget {
  const BackupPhysicalTestFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => PhysicalBackupPage(
      appBar: AppBar(
        leading: BackButton(onPressed: () => AtlasLink.back(context)),
        title: const Text('Test Daily wallet'),
      ),
      body: PhysicalBackupPage.instructions(
        heading: 'Write down your recovery phrase\nin the correct order',
        warning: 'Store it somewhere safe.',
        lastTest: 'Last backup test: 2026-11-25 16:30:00',
        sealedContent: const SizedBox.shrink(),
      ),
      nextLabel: 'Next',
    ),
  );
}
