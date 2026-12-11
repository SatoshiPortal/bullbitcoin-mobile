import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class ToolsFeeSourceFrame extends StatelessWidget {
  const ToolsFeeSourceFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _FeeSourceFixture(),
  );
}

class _FeeSourceFixture extends StatefulWidget {
  const _FeeSourceFixture();

  @override
  State<_FeeSourceFixture> createState() => _FeeSourceFixtureState();
}

class _FeeSourceFixtureState extends State<_FeeSourceFixture> {
  bool _electrum = true;

  @override
  Widget build(BuildContext context) => FeeSourcePage(
    title: 'Bitcoin fee source',
    onBack: () => AtlasLink.back(context),
    busy: false,
    options: [
      (
        label: 'Electrum',
        description: 'Estimates from your configured Electrum server.',
        icon: BullIcons.accountTree,
        selected: _electrum,
        onTap: () => setState(() => _electrum = true),
      ),
      (
        label: 'Mempool',
        description: 'Estimates from your configured Mempool server.',
        icon: BullIcons.showChart,
        selected: !_electrum,
        onTap: () => setState(() => _electrum = false),
      ),
    ],
  );
}
