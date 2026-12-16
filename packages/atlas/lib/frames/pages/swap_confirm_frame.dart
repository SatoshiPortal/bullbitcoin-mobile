import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class SwapConfirmFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapConfirmFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SwapConfirmPage(
      title: 'Confirm Swap',
      transferLabel: 'Internal Swap',
      amount: '125,000 sats',
      conversion: 'You entered 125.00 CAD · rate of 14:32',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
      details: const SizedBox.shrink(),
      internalReview: const (
        amount: '124,481',
        unit: 'SATS',
        amountsHidden: false,
        fiat: null,
        qualifier: 'Expected credit',
        fromLabel: 'From Bitcoin Wallet',
        debit: '−125,400 sats',
        toLabel: 'To',
        destination: 'Instant Payment Wallet',
        idLabel: 'Swap ID',
        id: 'demo-btc-liquid',
        copiedMessage: 'Copied to clipboard',
        feesLabel: 'Fees',
        fees: BullFeeSheet(
          title: 'Fee details',
          rows: [
            BullFeeLine(label: 'Original funding', value: '−125,400 sats'),
            BullFeeLine(label: 'Lockup network fee', value: '−400 sats'),
            BullFeeLine(label: 'Receive network fee', value: '−23 sats'),
            BullFeeLine(label: 'Server network fees', value: '−178 sats'),
            BullFeeLine(label: 'Swap fee', value: '−318 sats'),
          ],
          total: BullFeeLine(label: 'Total fees', value: '−919 sats'),
          afterTotal: [
            BullFeeLine(label: 'Expected credit', value: '+124,481 sats'),
          ],
          explanation: 'Fee amounts shown are for this payment.',
        ),
        loadingLabel: 'Loading',
        warnings: <BullNotice>[],
      ),
      actionLabel: 'Confirm',
      onAction: () => AtlasLink.open(
        context,
        'activity-swap',
        pathParameters: {'swapId': 'demo-btc-liquid'},
      ),
    ),
  );
}
