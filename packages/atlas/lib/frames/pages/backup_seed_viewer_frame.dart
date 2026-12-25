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
      onBack: () => AtlasLink.back(context),
      // Exercise the warning without ever supplying revealed content.
      onReveal: () => SeedViewerPage.showRevealWarning(context),
    ),
  );
}
