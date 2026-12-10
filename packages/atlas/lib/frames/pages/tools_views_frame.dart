import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ToolsViewsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ToolsViewsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ViewsPage(
      copy: (
        title: 'Views',
        backLabel: MaterialLocalizations.of(context).backButtonTooltip,
        addLabel: 'Add a view',
        renameLabel: 'Rename',
        deleteLabel: 'Delete',
        activeLabel: 'In use',
        backgroundTitle: 'Sync in the background',
        backgroundDescription: 'Lets this view’s public wallet data sync and notify while the app is locked. Seeds are never read.',
      ),
      views: [
        (
          id: 'personal',
          name: 'Personal',
          protectionLabel: 'No PIN',
          active: true,
          onActivate: null,
          onRename: () {},
          onDelete: null,
        ),
        (
          id: 'work',
          name: 'Work',
          protectionLabel: 'Protected',
          active: false,
          onActivate: () {},
          onRename: () {},
          onDelete: () {},
        ),
      ],
      background: (enabled: true, onChanged: (_) {}),
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
      onAdd: () {},
    ),
  );
}
