import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class SwapRescueFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapRescueFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _SwapRescueFixture(),
  );
}

class _SwapRescueFixture extends StatefulWidget {
  const _SwapRescueFixture();

  @override
  State<_SwapRescueFixture> createState() => _SwapRescueFixtureState();
}

class _SwapRescueFixtureState extends State<_SwapRescueFixture> {
  bool _checked = false;
  String? _wallet = 'liquid';

  @override
  Widget build(BuildContext context) => SwapRescuePage(
    title: 'Rescue swap',
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'move-swap-restore'),
    details: [
      const BullDetailsTableItem(label: 'Type', displayValue: 'Cross Chain'),
      const BullDetailsTableItem(label: 'Status', displayValue: 'Pending'),
      const BullDetailsTableItem(label: 'Amount', displayValue: '124,081 sats'),
      BullDetailsTableItem(
        label: 'Locked for you',
        displayValue: _checked ? '123,800 sats' : 'Could not be read',
      ),
      const BullDetailsTableItem(
        label: 'You locked',
        displayValue: '125,000 sats',
      ),
      const BullDetailsTableItem(label: 'Route', displayValue: 'BTC → L-BTC'),
      const BullDetailsTableItem(
        label: 'Created',
        displayValue: '2026-12-01 14:32',
      ),
      const BullDetailsTableItem(
        label: 'Swap ID',
        displayValue: 'demo-btc-liquid',
      ),
    ],
    warning: _checked
        ? (
            title: 'Amount is lower than expected',
            description: 'The swap provider locked less than expected. Restore only if you accept receiving the amount shown.',
          )
        : null,
    walletLabel: 'Restore to wallet',
    walletHint: 'Select a wallet',
    wallet: _wallet,
    wallets: const [
      BullPickerItem(value: 'liquid', label: 'Instant Payment Wallet'),
      BullPickerItem(value: 'reserve', label: 'Liquid Reserve'),
    ],
    onWalletChanged: (wallet) => setState(() => _wallet = wallet),
    retry: _checked
        ? null
        : (
            label: 'Check the amount again',
            onPressed: () => setState(() => _checked = true),
          ),
    rescueLabel: _checked ? 'Restore anyway' : 'Restore',
    onRescue: () =>
        AtlasLink.back(context, fallbackEntryId: 'move-swap-restore'),
  );
}
