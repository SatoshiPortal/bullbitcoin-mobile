import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

/// The send flow's review step (`send-payment`, route `/send`), as a real
/// frame.
///
/// The route hosts the whole mono send flow; this frame renders the confirm
/// step the flow lands on once an amount and a recipient are known, which is
/// the screen the `bull_ui` page owns. Amounts, fee and total are fixture values.
class SendPaymentFrame extends StatelessWidget {
  const SendPaymentFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) {
    return AtlasNavigableFrame(
      entry: entry,
      builder: (context) => PaymentReviewPage(
        title: 'Send',
        stepLabels: const ['Recipient', 'Amount', 'Confirm'],
        stepSemanticLabel: (index, label) => '${index + 1}: $label',
        hero: const BullAmountHero(
          amount: '250,000',
          unit: 'SATS',
          sign: BullAmountSign.debit,
          fiat: '≈ 6,842.00 CAD',
        ),
        facts: [
          const BullDetailsTableItem(
            label: 'From',
            displayValue: 'Bitcoin wallet',
            mutedLabel: true,
          ),
          BullDetailsTableItem(
            label: 'To',
            mutedLabel: true,
            displayWidget: BullTextLink(
              text: 'bc1qar0…zwf5mdq',
              textAlign: .end,
              onTap: () => BullBottomSheet.show<void>(
                context: context,
                child: const BullIdentifierSheet(
                  title: 'To',
                  value: 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq',
                  copyLabel: 'Copy',
                  copiedMessage: 'Copied to clipboard',
                ),
              ),
            ),
          ),
          BullDetailsTableItem(
            label: 'Note',
            mutedLabel: true,
            displayWidget: BullTextLink(
              text: 'Coffee',
              textAlign: .end,
              semanticsLabel: 'Note',
              onTap: () {},
            ),
          ),
          BullDetailsTableItem(
            label: 'Fees',
            mutedLabel: true,
            displayWidget: BullTextLink(
              text: '−1,240 sats',
              textAlign: .end,
              semanticsLabel: 'Fees: −1,240 sats',
              onTap: () => BullBottomSheet.show<void>(
                context: context,
                child: const BullFeeSheet(
                  title: 'Fee details',
                  rows: [
                    BullFeeLine(label: 'Network fee', value: '−1,240 sats'),
                  ],
                  total: BullFeeLine(label: 'Total fees', value: '−1,240 sats'),
                  explanation: 'Fee amounts shown are for this payment.',
                ),
              ),
            ),
          ),
          const BullDetailsTableItem(
            label: 'Total debit',
            displayValue: '−251,240 sats',
            mutedLabel: true,
          ),
        ],
        footer: BullActionStack(
          primary: BullStackAction(label: 'Confirm payment', onPressed: () {}),
        ),
        // Back returns to the page this one was opened from; the note is local
        // to the app's send flow and confirm has no broadcast to reach.
        onBack: () => AtlasLink.back(context),
      ),
    );
  }
}
