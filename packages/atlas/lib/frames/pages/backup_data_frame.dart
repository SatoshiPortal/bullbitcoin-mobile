import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show BackupMetadataIntroPage;
import 'package:material_ui/material_ui.dart';

class BackupDataFrame extends StatelessWidget {
  const BackupDataFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => BackupMetadataIntroPage(
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'backup-settings'),
      // Authorization and restore remain in the app.
      onCreate: () {},
      onRestore: () {},
    ),
  );
}
