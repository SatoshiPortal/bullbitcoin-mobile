import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

class SwapConfirmFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapConfirmFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'move-swap',
    builder: (context) => SwapConfirmPage(
      title: 'Confirm Swap',
      transferLabel: 'Internal Swap',
      amount: '125,000 sats',
      onBack: Navigator.canPop(context)
          ? () => Navigator.maybePop(context)
          : null,
      internalReview: (
        amount: '124,481',
        unit: 'SATS',
        amountsHidden: false,
        fiat: FormatAmount.fiat(124.481, 'CAD'),
        qualifier: 'Expected credit',
        fromLabel: 'From Secure Bitcoin',
        debit: '−125,400 sats',
        toLabel: 'To',
        destination: 'Instant payments',
        idLabel: 'Transfer ID',
        id: 'demo-btc-liquid',
        copiedMessage: 'Copied to clipboard',
        feesLabel: 'Fees',
        fees: const (
          title: 'Fee details',
          rows: [
            (label: 'Lockup network fee', value: '−400 sats'),
            (label: 'Receive network fee', value: '−23 sats'),
            (label: 'Server network fees', value: '−178 sats'),
            (label: 'Swap fee', value: '−318 sats'),
          ],
          total: (label: 'Total fees', value: '−919 sats'),
          afterTotal: [
            (label: 'Original funding', value: '−125,000 sats'),
            (label: 'Total debit', value: '−125,400 sats'),
            (label: 'Expected credit', value: '+124,481 sats'),
          ],
          explanation: 'Fee amounts shown are for this payment.',
        ),
        loadingLabel: 'Loading',
        warnings: [],
      ),
      actionLabel: 'Confirm',
      onAction: () => context.go(
        Uri.parse(
              AtlasLink.locationOf(
                'activity-swap',
                pathParameters: {'swapId': 'demo-btc-liquid'},
              ),
            )
            .replace(
              queryParameters: {
                'walletId': 'btc',
                'returnHome': 'true',
                if (MediaQuery.disableAnimationsOf(context) ||
                    MediaQuery.reduceMotionOf(context))
                  'view': 'details',
              },
            )
            .toString(),
      ),
    ),
  );
}
