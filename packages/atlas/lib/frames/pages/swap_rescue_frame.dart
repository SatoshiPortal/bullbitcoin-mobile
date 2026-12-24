import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart' show SwapRescuePage;
import 'package:material_ui/material_ui.dart' show StatefulBuilder;
import 'package:primitives/primitives.dart' show FormatAmount;

class SwapRescueFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SwapRescueFrame({required this.entry, super.key});

  @override
  State<SwapRescueFrame> createState() => _SwapRescueFrameState();
}

class _SwapRescueFrameState extends State<SwapRescueFrame> {
  var _checked = false;
  var _wallet = 'liquid';

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) => SwapRescuePage(
        title: 'Recover swap',
        onBack: () =>
            AtlasLink.back(context, fallbackEntryId: 'move-swap-restore'),
        details: (
          created: (label: 'Created', value: '2026-12-01 14:32'),
          identifier: (
            label: 'Transfer ID',
            value: 'demo-btc-liquid',
            copiedMessage: 'Copied to clipboard',
          ),
          type: (label: 'Type', value: 'Cross-chain'),
          status: (label: 'Transfer status', value: 'Pending'),
          providerLockup: _checked
              ? (label: 'Locked for you', value: FormatAmount.sats(118000))
              : null,
          ownLockup: _checked
              ? (label: 'You locked', value: FormatAmount.sats(125000))
              : null,
          route: (label: 'Route', value: 'BTC → L-BTC'),
        ),
        warning: _checked
            ? (
                title: 'Amount is lower than expected',
                description: 'The swap provider locked less than expected. Restore only if you accept receiving the amount shown.',
              )
            : (
                title: 'Amount could not be checked',
                description: 'Your own lockup could not be read, so the amount to receive cannot be compared with it. Restore only if the amount shown is what you expect.',
              ),
        walletLabel: 'Restore to wallet',
        walletHint: 'Select a wallet',
        wallet: _wallet,
        wallets: const [
          (value: 'liquid', label: 'Instant payments'),
          (value: 'reserve', label: 'Liquid Reserve'),
        ],
        onWalletChanged: (wallet) => refresh(() => _wallet = wallet),
        retry: _checked
            ? null
            : (
                label: 'Check the amount again',
                onPressed: () => refresh(() => _checked = true),
              ),
        rescueLabel: 'Restore anyway',
        onRescue: () {},
      ),
    ),
  );
}
