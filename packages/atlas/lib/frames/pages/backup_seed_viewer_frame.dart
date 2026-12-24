import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:all_seed_view_pages/all_seed_view_pages.dart'
    show SeedViewerPage;
import 'package:material_ui/material_ui.dart';

class BackupSeedViewerFrame extends StatelessWidget {
  const BackupSeedViewerFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SeedViewerPage(
      title: 'Seed Viewer',
      onBack: () => AtlasLink.back(context),
      revealLabel: 'Show Seeds',
      onReveal: () async {
        // The warning is previewable; neither branch ever supplies content.
        await SeedViewerPage.showConfirmSheet(
          context: context,
          title: 'Security Warning',
          message:
              'Displaying seed phrases is a security risk. Anyone who sees '
              'your seed phrase can access your funds. Make sure you are in '
              'a private location and that no one can see your screen.',
          confirmLabel: 'I Understand',
          cancelLabel: 'Cancel',
        );
      },
    ),
  );
}
