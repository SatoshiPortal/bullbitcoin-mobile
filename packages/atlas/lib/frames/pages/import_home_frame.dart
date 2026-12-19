import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

import '../import_fixtures.dart';

class ImportHomeFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportHomeFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      return ImportHomePage(
        genericActions: [
          for (final option in importHomeGenericOptions)
            _action(context, option),
        ],
        hardwareActions: [
          for (final option in importHomeHardwareOptions(variant))
            _action(context, option),
        ],
      );
    },
  );

  ImportHomeActionData _action(BuildContext context, ImportHomeOption option) =>
      (
        option: option,
        onTap: () => AtlasLink.open(context, importHomeRoute(option)),
      );
}
