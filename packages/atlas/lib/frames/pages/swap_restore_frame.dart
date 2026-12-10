import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class SwapRestoreFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapRestoreFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SwapRestoreView(
      title: 'Swap Restore',
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'move-swap-settings'),
      emptyLabel: 'No swaps found to restore',
      actionableLabel: 'You can attempt recovering 1 swap. It may already be in a terminal status.',
      recoverableTitle: 'Recoverable',
      allTitle: 'All swaps',
      recoverable: [
        SwapRestoreRowData(
          kind: 'Cross Chain',
          shortId: 'demo-btc-liq…',
          detail: '124,081 sats · 2026-12-01',
          completedLabel: 'Completed',
          onRescue: () => AtlasLink.open(context, 'move-swap-rescue'),
        ),
      ],
      others: const [
        SwapRestoreRowData(
          kind: 'Lightning Receive',
          shortId: 'demo-ln-in',
          detail: '40,000 sats · 2026-11-29',
          completedLabel: 'Completed',
        ),
      ],
    ),
  );
}
