import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class SwapFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: (_) => const _SwapFixture());
}

class _SwapFixture extends StatefulWidget {
  const _SwapFixture();

  @override
  State<_SwapFixture> createState() => _SwapFixtureState();
}

class _SwapFixtureState extends State<_SwapFixture> {
  String _amount = '125000';

  @override
  Widget build(BuildContext context) => SwapPage(
    title: 'Swap',
    doneLabel: 'Done',
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
    description: 'Swap Bitcoin seamlessly between your wallets. Only keep funds in the Instant Payment Wallet for day-to-day spending.',
    transferMode: const (label: 'Internal Swap', value: false, onChanged: null),
    from: const BullDropdown<String>(
      items: [BullPickerItem(value: 'btc', label: 'Bitcoin Wallet (BTC)')],
      value: 'btc',
      onChanged: null,
    ),
    to: const Padding(
      padding: EdgeInsets.only(top: 12),
      child: BullDropdown<String>(
        items: [
          BullPickerItem(
            value: 'liquid',
            label: 'Instant Payment Wallet (L-BTC)',
          ),
        ],
        value: 'liquid',
        onChanged: null,
      ),
    ),
    amount: BullInputText(
      value: _amount,
      semanticLabel: 'Amount',
      suffixText: 'sats',
      digitsOnly: true,
      onChanged: (amount) => setState(() => _amount = amount),
    ),
    balance: const Column(
      crossAxisAlignment: .start,
      children: [
        BullText('Available balance: 340,000 sats', role: .label),
        Gap(8),
        BullText('Swap limits: 25,000–250,000 sats', role: .label),
      ],
    ),
    advanced: (
      label: 'Advanced Options',
      onPressed: () => BullBottomSheet.show(
        context: context,
        child: const Padding(
          padding: EdgeInsets.all(24),
          child: BullText('Network fee rate: 3.2 sat/vB'),
        ),
      ),
    ),
    continueLabel: 'Continue',
    // The review is a fixed quote, not a quote for other entered amounts.
    onContinue: _amount == '125000'
        ? () => AtlasLink.open(context, 'move-swap-confirm')
        : null,
  );
}
