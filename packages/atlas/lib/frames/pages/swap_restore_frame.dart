import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:swap_pages/swap_pages.dart'
    show SwapRestoreKind, SwapRestorePage, SwapRestoreRowData;
import 'package:material_ui/material_ui.dart';

class SwapRestoreFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapRestoreFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SwapRestorePage(
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'move-swap-settings'),
      actionableCount: 1,
      recoverable: [
        SwapRestoreRowData(
          kind: SwapRestoreKind.crossChain,
          shortId: 'demo-btc-liq…',
          amountSat: 124081,
          date: DateTime(2026, 12, 1),
          onRescue: () =>
              AtlasLink.follow(context, AtlasNavigationAction.openSwapRescue),
        ),
      ],
      others: [
        SwapRestoreRowData(
          kind: SwapRestoreKind.lightningReceive,
          shortId: 'demo-ln-in',
          amountSat: 40000,
          date: DateTime(2026, 11, 29),
        ),
      ],
    ),
  );
}
