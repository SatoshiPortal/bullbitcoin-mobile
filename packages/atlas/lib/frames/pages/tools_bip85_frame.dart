import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/tools_fixtures.dart';
import 'package:bip85_pages/bip85_pages.dart' show Bip85Page;
import 'package:material_ui/material_ui.dart';

class ToolsBip85Frame extends StatelessWidget {
  const ToolsBip85Frame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => Bip85Page(
      onBack: () => AtlasLink.back(context),
      onDeriveMnemonic: null,
      onDeriveHex: null,
      loading: false,
      derivationCount: 0,
      derivationBuilder: noBip85Derivation,
    ),
  );
}
