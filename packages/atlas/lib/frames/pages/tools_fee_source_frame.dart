import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

class ToolsFeeSourceFrame extends StatefulWidget {
  const ToolsFeeSourceFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<ToolsFeeSourceFrame> createState() => _ToolsFeeSourceFrameState();
}

class _ToolsFeeSourceFrameState extends State<ToolsFeeSourceFrame> {
  bool _electrum = true;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) => FeeSourcePage(
        title: 'Bitcoin fee source',
        onBack: () => AtlasLink.back(context),
        busy: false,
        options: [
          (
            label: 'Electrum',
            description: 'Estimates from your configured Electrum server.',
            icon: BullIcons.accountTree,
            selected: _electrum,
            onTap: () => setPageState(() => _electrum = true),
          ),
          (
            label: 'Mempool',
            description: 'Estimates from your configured Mempool server.',
            icon: BullIcons.showChart,
            selected: !_electrum,
            onTap: () => setPageState(() => _electrum = false),
          ),
        ],
      ),
    ),
  );
}
