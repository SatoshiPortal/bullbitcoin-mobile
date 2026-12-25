import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/viewer/atlas_map_preview.dart';
import 'package:btc_map_pages/btc_map_pages.dart' show MerchantMapPage;
import 'package:material_ui/material_ui.dart';

class ToolsMapFrame extends StatelessWidget {
  const ToolsMapFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => MerchantMapPage(
      onBack: () => AtlasLink.back(context),
      map: const AtlasMapPreview(),
      syncing: false,
      merchantList: const AtlasMerchantSheetPreview(),
      failure: null,
    ),
  );
}
