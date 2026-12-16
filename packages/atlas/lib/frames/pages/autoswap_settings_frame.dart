import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

class AutoSwapSettingsFrame extends StatefulWidget {
  final AtlasEntry entry;

  const AutoSwapSettingsFrame({required this.entry, super.key});

  @override
  State<AutoSwapSettingsFrame> createState() => _AutoSwapSettingsFrameState();
}

class _AutoSwapSettingsFrameState extends State<AutoSwapSettingsFrame> {
  bool _enabled = true;
  String _target = '50000';
  String _maximum = '150000';
  String _fee = '1.5';
  String _wallet = 'savings';

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) => AutoSwapSettingsPage(
        title: 'Auto Swap Settings',
        doneLabel: 'Done',
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
        loading: false,
        enabled: _enabled,
        enabledLabel: 'Enable Auto Swap',
        onEnabledChanged: (value) => setPageState(() => _enabled = value),
        targetBalanceData: (
          label: 'Target Instant Wallet Balance',
          value: _target,
          unit: 'sats',
          description: 'Your instant payment wallet balance will return to this target balance after an autoswap.',
          onChanged: (value) => setPageState(() => _target = value),
        ),
        triggerBalanceData: (
          label: 'Maximum Instant Wallet Balance',
          value: _maximum,
          unit: 'sats',
          description: 'Autoswap will trigger when your balance goes above this maximum balance.',
          onChanged: (value) => setPageState(() => _maximum = value),
        ),
        maximumFeeData: (
          label: 'Max Swap Fee',
          value: _fee,
          unit: '%',
          description: 'If total swap fee is above the set percentage, the auto-swap will be blocked',
          onChanged: (value) => setPageState(() => _fee = value),
        ),
        walletData: (
          label: 'Recipient Bitcoin Wallet',
          value: _wallet,
          items: const [
            BullPickerItem(value: 'savings', label: 'Bitcoin Wallet'),
            BullPickerItem(value: 'reserve', label: 'Bitcoin Reserve'),
          ],
          description: 'Choose which Bitcoin wallet will receive the transferred funds (required)',
          onChanged: (value) => setPageState(() => _wallet = value),
        ),
      ),
    ),
  );
}
