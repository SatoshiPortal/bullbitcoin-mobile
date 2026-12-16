import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:material_ui/material_ui.dart';

class ReceiveLightningFrame extends StatelessWidget {
  const ReceiveLightningFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const ReceiveAmountFixture(editing: false),
  );
}
