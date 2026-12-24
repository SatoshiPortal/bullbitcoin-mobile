import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:swap_pages/swap_pages.dart'
    show SwapRestorePage, SwapRestoreRowData;
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

class SwapRestoreFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapRestoreFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SwapRestorePage(
      title: 'Swap Restore',
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'move-swap-settings'),
      emptyLabel: 'No swaps found to restore',
      actionableLabel: 'You can attempt recovering 1 swap. It may already be in a terminal status.',
      recoverableTitle: 'Recoverable',
      allTitle: 'All swaps',
      recoverable: [
        SwapRestoreRowData(
          kind: 'Cross-chain',
          shortId: 'demo-btc-liq…',
          detail: '${FormatAmount.sats(124081)} · 2026-12-01',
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
