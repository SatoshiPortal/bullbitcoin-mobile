import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

class SendBroadcastFrame extends StatefulWidget {
  const SendBroadcastFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<SendBroadcastFrame> createState() => _SendBroadcastFrameState();
}

class _SendBroadcastFrameState extends State<SendBroadcastFrame> {
  bool _reviewing = false;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) => BroadcastSignedTxPage(
        title: 'Broadcast signed transaction',
        pasteHint: 'Paste a PSBT or transaction HEX',
        cameraLabel: 'Camera',
        nfcLabel: 'NFC',
        pushTxLabel: 'PushTx',
        broadcastLabel: 'Broadcast',
        doneLabel: 'Done',
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'send-payment'),
        onPaste: (value) =>
            setPageState(() => _reviewing = value.trim().isNotEmpty),
        onCamera: () => AtlasLink.open(context, 'send-broadcast-scan-qr'),
        // Matches a device without NFC; PushTx scan remains reachable.
        onNfc: null,
        onScanPushTx: () => AtlasLink.open(context, 'send-broadcast-scan-nfc'),
        onDone: () => AtlasLink.back(context),
        review: _reviewing
            ? const BroadcastTransactionReview(
                hero: BullAmountHero(
                  amount: '125,000',
                  unit: 'SATS',
                  sign: BullAmountSign.debit,
                ),
                rows: [
                  BullDetailsTableItem(
                    label: 'Network',
                    displayValue: 'Bitcoin',
                  ),
                  BullDetailsTableItem(
                    label: 'Network fee',
                    displayValue: '482 sats (2.1 sat/vB)',
                  ),
                  BullDetailsTableItem(
                    label: 'Recipient',
                    displayValue: 'bc1qexample...9x0a',
                  ),
                ],
              )
            : null,
        onBroadcast: _reviewing
            ? () => BullSnackBar.show(
                context,
                message: 'Transactions are not broadcast from the atlas.',
              )
            : null,
      ),
    ),
  );
}
