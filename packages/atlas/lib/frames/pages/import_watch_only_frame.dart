import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportWatchOnlyIssue, ImportWatchOnlyPage;
import 'package:material_ui/material_ui.dart';

class ImportWatchOnlyFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportWatchOnlyFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ImportWatchOnlyPage(
      input: '',
      issue: switch (AtlasFixtureVariants.of(context, entry.id)) {
        'invalid-format' => ImportWatchOnlyIssue.invalidFormat,
        _ => null,
      },
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'import-home'),
      onChanged: (_) {},
      onScan: () => AtlasLink.open(context, 'import-watch-only-scan'),
      onPaste: () {},
      onClear: () {},
      onSubmit: null,
    ),
  );
}
