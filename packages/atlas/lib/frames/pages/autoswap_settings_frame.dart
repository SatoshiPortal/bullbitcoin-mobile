import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/widgets.dart';

class AutoSwapSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const AutoSwapSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) {
      var target = '50000';
      var maximum = '150000';
      var fee = '1.5';
      var wallet = 'savings';
      return StatefulBuilder(
        builder: (context, update) => AutoSwapSettingsPage(
          title: 'Auto swap',
          doneLabel: 'Done',
          onBack: () =>
              AtlasLink.back(context, fallbackEntryId: 'move-swap-settings'),
          loading: false,
          ready: true,
          targetBalance: (
            label: 'Target Instant Wallet Balance',
            value: target,
            unit: 'sats',
            description: 'Your instant payment wallet balance will return to this target balance after an autoswap.',
            error: null,
            onToggleUnit: null,
            onChanged: (value) => update(() => target = value),
          ),
          triggerBalance: (
            label: 'Maximum Instant Wallet Balance',
            value: maximum,
            unit: 'sats',
            description: 'Autoswap will trigger when your balance goes above this maximum balance.',
            error: null,
            onToggleUnit: null,
            onChanged: (value) => update(() => maximum = value),
          ),
          maximumFee: (
            label: 'Max Swap Fee',
            value: fee,
            unit: '%',
            description: 'If total swap fee is above the set percentage, the auto-swap will be blocked',
            error: null,
            onToggleUnit: null,
            onChanged: (value) => update(() => fee = value),
          ),
          wallet: (
            label: 'Recipient Bitcoin Wallet',
            hint: 'Select a wallet',
            description: 'Choose which Bitcoin wallet will receive the transferred funds (required)',
            selectedId: wallet,
            icon: null,
            wallets: const [
              (id: 'savings', label: 'Bitcoin Wallet'),
              (id: 'reserve', label: 'Bitcoin Reserve'),
            ],
            onChanged: (value) => update(() => wallet = value),
          ),
        ),
      );
    },
  );
}
