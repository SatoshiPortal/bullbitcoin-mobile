import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeAccelerateFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeAccelerateFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialPathParameters: const {'orderId': 'demo-order-1'},
    builder: (context) => ExchangeAcceleratePage(
      confirmExpressWithdrawal: 'Confirm express withdrawal',
      networkFeeExplanation: 'The Bitcoin network fee will be deducted from the amount you receive and collected by the Bitcoin miners',
      networkFees: 'Network fees',
      estimatedFeeValue: 'Estimated fee value',
      networkFeeRate: 'Network fee rate',
      confirmationTime: 'Confirmation time',
      confirmationTimeValue: '~10 minutes',
      waitForFreeWithdrawal: 'Wait for free withdrawal',
      confirmExpress: 'Confirm express',

      networkFee: '1,250 sats',
      estimatedFee: '1.75 CAD',
      feeRate: '5.00 sat/vB',
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'exchange-dashboard'),
      onConfirm: () {},
    ),
  );
}
