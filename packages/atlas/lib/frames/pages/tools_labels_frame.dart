import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:label_editor_pages/label_editor_pages.dart' show LabelsPage;
import 'package:material_ui/material_ui.dart';

class ToolsLabelsFrame extends StatelessWidget {
  const ToolsLabelsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => LabelsPage(
      onBack: () => AtlasLink.back(context),
      onImport: null,
      onExport: null,
      loading: false,
    ),
  );
}
