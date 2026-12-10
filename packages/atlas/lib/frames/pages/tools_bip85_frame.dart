import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ToolsBip85Frame extends StatelessWidget {
  const ToolsBip85Frame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => Bip85Page(
      title: 'BIP85 Deterministic Entropies',
      warning: 'Experimental \nBackup your derivation paths manually',
      mnemonicLabel: 'Next Mnemonic',
      hexLabel: 'Next HEX',
      onBack: () => AtlasLink.back(context),
    ),
  );
}
