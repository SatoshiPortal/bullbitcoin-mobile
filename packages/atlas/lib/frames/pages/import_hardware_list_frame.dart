import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

import '../import_fixtures.dart';

class ImportHardwareListFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportHardwareListFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      return ImportHardwareListPage(
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'import-home'),
        devices: [
          for (final device in importHardwareListOptions(variant))
            (
              device: device,
              onTap: () => AtlasLink.open(context, importHardwareRoute(device)),
            ),
        ],
      );
    },
  );
}
