import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_identifier_actions.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/send_fixtures.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:scanning_pages/scanning_pages.dart'
    show NfcSessionPolling, NfcSessionPrompt, NfcSessionSheet;
import 'package:send_pages/send_pages.dart'
    show
        BroadcastReviewDetails,
        BroadcastSignedTxIssue,
        BroadcastSignedTxPage,
        BroadcastTransactionReview;

void _inert() {}

const BroadcastReviewDetails _review = (
  transactionId: (
    position: 0,
    value: '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
    amountSat: null,
    isTransactionId: true,
    onShare: _inert,
    onExplore: null,
  ),
  inputs: [
    (
      position: 1,
      value: sendDemoInputAddress,
      amountSat: 150000,
      isTransactionId: false,
      onShare: _inert,
      onExplore: atlasIdentifierExplorer,
    ),
  ],
  recipients: [
    (
      position: 1,
      value: sendDemoBitcoinAddress,
      amountSat: 125000,
      isTransactionId: false,
      onShare: _inert,
      onExplore: atlasIdentifierExplorer,
    ),
  ],
  change: (
    position: 0,
    value: sendDemoChangeAddress,
    amountSat: 24518,
    isTransactionId: false,
    onShare: _inert,
    onExplore: atlasIdentifierExplorer,
  ),
  satPerVbyte: 2.1,
  feeSat: 482,
  totalDebitedSat: 125482,
  totalOutputsSat: 149518,
  paidSat: 125000,
);

class SendBroadcastFrame extends StatelessWidget {
  const SendBroadcastFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      return BroadcastSignedTxPage(
        forSend: false,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'send-payment'),
        onPaste: (_) {},
        onCamera: () =>
            AtlasLink.follow(context, AtlasNavigationAction.scanBroadcastQr),
        onNfc: () => AtlasLink.follow(
          context,
          AtlasNavigationAction.readColdcardNfc,
          onOverlay: () => NfcSessionSheet.show(
            context,
            prompt: const NfcSessionPrompt.signedColdcardTransaction(),
            scanner: const NfcSessionPolling(),
          ),
        ),
        onScanPushTx: () =>
            AtlasLink.follow(context, AtlasNavigationAction.scanBroadcastNfc),
        onDone: () =>
            AtlasLink.follow(context, AtlasNavigationAction.finishSend),
        successImage: variant == 'success' ? BullBrandAssets.success : null,
        error: variant == 'invalid'
            ? BroadcastSignedTxIssue.invalidTransaction
            : null,
        review: variant == 'review'
            ? const BroadcastTransactionReview(details: _review)
            : null,
      );
    },
  );
}
