import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/viewer/atlas_mnemonic_entry.dart';
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportMnemonicPage;
import 'package:material_ui/material_ui.dart';

class ImportMnemonicFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportMnemonicFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ImportMnemonicPage(
      isLoading: false,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'import-home'),
      entry: AtlasMnemonicEntry(
        onContinue: () => AtlasLink.open(context, 'import-script-type'),
      ),
    ),
  );
}
