import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/tools_fixtures.dart';
import 'package:views_pages/views_pages.dart' show ViewsPage;
import 'package:material_ui/material_ui.dart';

class ToolsViewsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ToolsViewsFrame({super.key, required this.entry});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final active = AtlasFixtureVariants.of(context, entry.id);
      return ViewsPage(
        views: [
          for (final row in viewsFixtureRows)
            (
              id: row.id,
              name: row.name,
              protected: row.protected,
              active: active == row.id,
              onActivate: active == row.id
                  ? null
                  : () =>
                        AtlasFixtureVariants.select(context, entry.id, row.id),
              onRename: () =>
                  AtlasLink.follow(context, AtlasNavigationAction.nameView),
              onDelete: active == row.id
                  ? null
                  : () => AtlasLink.follow(
                      context,
                      AtlasNavigationAction.confirmViewDelete,
                    ),
            ),
        ],
        failureMessage: null,
        background: (enabled: true, onChanged: null),
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
        onAdd: () => AtlasLink.follow(context, AtlasNavigationAction.nameView),
      );
    },
  );
}
