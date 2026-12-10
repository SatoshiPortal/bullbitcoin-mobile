import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_pages/bull_pages.dart';
import 'package:bull_ui/bull_ui.dart';

/// The send flow's review step (`send-payment`, route `/send`), as a real
/// frame.
///
/// The route hosts the whole mono send flow; this frame renders the confirm
/// step the flow lands on once an amount and a recipient are known, which is
/// the screen `bull_pages` owns. Amounts, fee and total are fixture values.
class SendPaymentFrame extends StatelessWidget {
  const SendPaymentFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) {
    return AtlasNavigableFrame(
      entry: entry,
      builder: (context) => PaymentReviewView(
        title: 'Send',
        stepLabels: const ['Recipient', 'Amount', 'Confirm'],
        stepSemanticLabel: (index, label) => '${index + 1}: $label',
        youSendLabel: 'You send',
        amount: Text(
          '250 000 sats',
          textAlign: TextAlign.center,
          style: context.bullType.headline,
        ),
        equivalent: '≈ 6 842.00 CAD',
        recipients: [
          (
            label: 'To',
            value: Text(
              'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq',
              textAlign: TextAlign.end,
              style: context.bullType.label.copyWith(
                color: context.bull.textMuted,
              ),
            ),
          ),
        ],
        fromLabel: 'From',
        source: Text('Bitcoin wallet', style: context.bullType.body),
        editLabel: 'Edit',
        noteLabel: 'Note',
        note: 'Coffee',
        feeLabel: 'Network fee',
        fee: Text('1 240 sats', style: context.bullType.body),
        feeDetail: 'Fast · 12 sat/vB',
        totalLabel: 'Total',
        total: Text(
          '251 240 sats',
          textAlign: TextAlign.end,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
        ),
        totalEquivalent: '≈ 6 875.00 CAD',
        confirmLabel: 'Confirm payment',
        // Back returns to the page this one was opened from; the note is local
        // to the app's send flow and confirm has no broadcast to reach.
        onBack: () => AtlasLink.back(context),
        onNote: () {},
        onConfirm: () {},
      ),
    );
  }
}
