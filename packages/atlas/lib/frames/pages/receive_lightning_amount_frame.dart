import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:material_ui/material_ui.dart';

class ReceiveLightningAmountFrame extends StatelessWidget {
  const ReceiveLightningAmountFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const ReceiveAmountFixture(editing: true),
  );
}
