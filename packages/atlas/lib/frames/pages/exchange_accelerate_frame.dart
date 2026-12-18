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
      copy: (
        title: 'Accelerate',
        headline: 'Get it faster',
        message: 'Your payout waits for the next free batch. Pay the network fee to send it now.',
        feeRate: 'Network fee rate',
        networkFees: 'Network fees',
        confirmationTime: 'Confirmation time',
        explanation: 'The Bitcoin network fee will be deducted from the amount you receive and collected by the Bitcoin miners',
        confirm: 'Confirm express withdrawal',
        wait: 'Wait for free withdrawal',
      ),
      feeRate: '12 sat/vB',
      networkFee: '1,692 sats',
      networkFeeFiat: '≈ 1.03 CAD',
      confirmationTime: '~10 minutes',
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'exchange-dashboard'),
      onConfirm: () {},
    ),
  );
}
