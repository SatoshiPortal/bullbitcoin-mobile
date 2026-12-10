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
    builder: (context) => SwapConfirmView(
      title: 'Confirm Swap',
      transferLabel: 'Internal Swap',
      amount: '125,000 sats',
      conversion: 'You entered 125.00 CAD · rate of 14:32',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
      details: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          children: [
            for (final (label, value) in const [
              ('From', 'Bitcoin Wallet (BTC)'),
              ('To', 'Instant Payment Wallet (L-BTC)'),
              ('Swap ID', 'demo-btc-liquid'),
              ('Send Amount', '125,000 sats'),
              ('Receive Amount', '124,081 sats'),
              ('Send Network Fee', '400 sats'),
              ('Swap Fee', '519 sats'),
            ]) ...[
              BullConfirmationRow(
                title: label,
                details: BullText(value, textAlign: .end),
              ),
              Container(height: 1, color: context.bull.border),
            ],
          ],
        ),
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
