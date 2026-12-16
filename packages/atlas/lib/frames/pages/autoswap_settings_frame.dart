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
  bool _btc = false;
  String _target = '50000';
  String _maximum = '150000';
  String _fee = '1.5';
  String _wallet = 'savings';

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) {
        final unit = _btc ? 'BTC' : 'sats';
        return AutoSwapSettingsPage(
          title: 'Auto Swap Settings',
          doneLabel: 'Done',
          onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
          loading: false,
          enabled: _enabled,
          enabledLabel: 'Enable Auto Swap',
          onEnabledChanged: (value) => setPageState(() => _enabled = value),
          targetBalance: (
            label: 'Target Instant Wallet Balance',
            value: _target,
            unit: unit,
            onToggleUnit: () => setPageState(() => _btc = !_btc),
            error: null,
            description: 'Your instant payment wallet balance will return to this target balance after an autoswap.',
            focusNode: null,
            onChanged: (value) => setPageState(() => _target = value),
          ),
          triggerBalance: (
            label: 'Maximum Instant Wallet Balance',
            value: _maximum,
            unit: unit,
            onToggleUnit: () => setPageState(() => _btc = !_btc),
            error: null,
            description: 'Autoswap will trigger when your balance goes above this maximum balance.',
            focusNode: null,
            onChanged: (value) => setPageState(() => _maximum = value),
          ),
          maximumFee: (
            label: 'Max Swap Fee',
            value: _fee,
            unit: '%',
            onToggleUnit: null,
            error: null,
            description: 'If total swap fee is above the set percentage, the auto-swap will be blocked',
            focusNode: null,
            onChanged: (value) => setPageState(() => _fee = value),
          ),
          wallet: (
            label: 'Recipient Bitcoin Wallet',
            requiredLabel: _enabled ? '*' : null,
            value: _wallet,
            items: const [
              (value: 'savings', label: 'Bitcoin Wallet', leading: null),
              (value: 'reserve', label: 'Bitcoin Reserve', leading: null),
            ],
            hint: 'Select a Bitcoin wallet',
            validator: null,
            description: 'Choose which Bitcoin wallet will receive the transferred funds (required)',
            descriptionIsError: false,
            onChanged: (value) => setPageState(() => _wallet = value),
          ),
        );
      },
    ),
  );
}
