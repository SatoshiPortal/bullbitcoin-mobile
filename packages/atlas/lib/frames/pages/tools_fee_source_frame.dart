import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class ToolsFeeSourceFrame extends StatelessWidget {
  const ToolsFeeSourceFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final session = AtlasWalletScope.of(context);
      final electrum = session.electrumFees;
      return FeeSourcePage(
        title: 'Fee estimates source',
        onBack: () => AtlasLink.back(context),
        busy: false,
        defaultLabel: 'Default',
        defaultOption: 'Mempool',
        caption: 'Only used for Bitcoin. Liquid fees are fixed; Regtest always uses Electrum.',
        options: [
          (
            label: 'Mempool',
            description:
                'Live fee rates from your Mempool server (Wallet › Servers).',
            icon: BullIcons.showChart,
            selected: !electrum,
            onTap: () => session.electrumFees = false,
          ),
          (
            label: 'Electrum',
            description: 'Fee estimate from your Electrum server.',
            icon: BullIcons.accountTree,
            selected: electrum,
            onTap: () => session.electrumFees = true,
          ),
        ],
      );
    },
  );
}
