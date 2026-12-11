import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class AutoSwapSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const AutoSwapSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _AutoSwapSettingsFixture(),
  );
}

class _AutoSwapSettingsFixture extends StatefulWidget {
  const _AutoSwapSettingsFixture();

  @override
  State<_AutoSwapSettingsFixture> createState() =>
      _AutoSwapSettingsFixtureState();
}

class _AutoSwapSettingsFixtureState extends State<_AutoSwapSettingsFixture> {
  bool _enabled = true;
  String _target = '50000';
  String _maximum = '150000';
  String _fee = '1.5';
  String _wallet = 'savings';

  @override
  Widget build(BuildContext context) => AutoSwapSettingsPage(
    title: 'Auto Swap Settings',
    doneLabel: 'Done',
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
    loading: false,
    enabled: _enabled,
    enabledLabel: 'Enable Auto Swap',
    onEnabledChanged: (value) => setState(() => _enabled = value),
    targetBalance: _field(
      label: 'Target Instant Wallet Balance',
      value: _target,
      unit: 'sats',
      description: 'Your instant payment wallet balance will return to this target balance after an autoswap.',
      onChanged: (value) => setState(() => _target = value),
    ),
    triggerBalance: _field(
      label: 'Maximum Instant Wallet Balance',
      value: _maximum,
      unit: 'sats',
      description: 'Autoswap will trigger when your balance goes above this maximum balance.',
      onChanged: (value) => setState(() => _maximum = value),
    ),
    maximumFee: _field(
      label: 'Max Swap Fee',
      value: _fee,
      unit: '%',
      description: 'If total swap fee is above the set percentage, the auto-swap will be blocked',
      onChanged: (value) => setState(() => _fee = value),
    ),
    wallet: Column(
      crossAxisAlignment: .stretch,
      children: [
        const BullText('Recipient Bitcoin Wallet', role: .body),
        const Gap(8),
        BullDropdown<String>(
          value: _wallet,
          items: const [
            BullPickerItem(value: 'savings', label: 'Bitcoin Wallet'),
            BullPickerItem(value: 'reserve', label: 'Bitcoin Reserve'),
          ],
          onChanged: (value) => setState(() => _wallet = value),
        ),
        const Gap(8),
        const BullText(
          'Choose which Bitcoin wallet will receive the transferred funds (required)',
          role: .label,
        ),
      ],
    ),
  );

  Widget _field({
    required String label,
    required String value,
    required String unit,
    required String description,
    required ValueChanged<String> onChanged,
  }) => Column(
    crossAxisAlignment: .stretch,
    children: [
      BullText(label, role: .body),
      const Gap(8),
      BullInputText(
        value: value,
        semanticLabel: label,
        suffixText: unit,
        onlyNumbers: true,
        onChanged: onChanged,
      ),
      const Gap(8),
      BullText(description, role: .label),
    ],
  );
}
