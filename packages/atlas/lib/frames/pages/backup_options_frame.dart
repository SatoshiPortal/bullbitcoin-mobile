import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:backups_pages/backups_pages.dart' show BackupOptionsPage;
import 'package:material_ui/material_ui.dart';

class BackupOptionsFrame extends StatelessWidget {
  const BackupOptionsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => BackupOptionsPage(
      onBack: () => AtlasLink.back(context),
      onEncrypted: () => AtlasLink.open(context, 'backup-recoverbull'),
      onPhysical: () => AtlasLink.open(context, 'start-physical-recovery'),
    ),
  );
}
