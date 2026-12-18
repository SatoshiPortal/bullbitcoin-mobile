import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ToolsLabelsFrame extends StatelessWidget {
  const ToolsLabelsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => LabelsPage(
      title: 'Labels',
      description:
          'Import or export wallet labels using the BIP329 standard format.',
      importLabel: 'Import labels',
      importSubtitle: 'From a .jsonl file',
      exportLabel: 'Export labels',
      exportSubtitle: 'Save or share a .jsonl file',
      onBack: () => AtlasLink.back(context),
    ),
  );
}
