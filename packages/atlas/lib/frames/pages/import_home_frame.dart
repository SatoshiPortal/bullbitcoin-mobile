import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportHomePage;
import 'package:material_ui/material_ui.dart';

class ImportHomeFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportHomeFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      return ImportHomePage(
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
        onRecoveryPhrase: () => AtlasLink.open(context, 'import-mnemonic'),
        onHardware: variant == 'no-hardware'
            ? null
            : () => AtlasLink.open(context, 'import-hardware'),
        onWatchOnly: () => AtlasLink.open(context, 'import-watch-only'),
      );
    },
  );
}
