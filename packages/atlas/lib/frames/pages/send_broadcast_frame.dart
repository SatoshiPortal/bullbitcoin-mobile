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
  bool _showBtc = false;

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
        onNfc: () => AtlasLink.open(context, 'send-broadcast-scan-nfc'),
        onScanPushTx: () => AtlasLink.open(context, 'send-broadcast-scan-nfc'),
        onDone: () => AtlasLink.back(context),
        review: _reviewing
            ? BroadcastTransactionReview(
                hero: (
                  amount: _showBtc ? '0.00125' : '125,000',
                  unit: _showBtc ? 'BTC' : 'SATS',
                  unitTooltip: _showBtc ? 'Switch to sats' : 'Switch to BTC',
                  onUnitTap: () => setPageState(() => _showBtc = !_showBtc),
                  sign: BullAmountSign.debit,
                  fiat: null,
                  status: null,
                ),
                rows: const [
                  BroadcastReviewTextRow(
                    label: 'Network',
                    displayValue: 'Bitcoin',
                  ),
                  BroadcastReviewTextRow(
                    label: 'Network fee',
                    displayValue: '482 sats (2.1 sat/vB)',
                  ),
                  BroadcastReviewTextRow(
                    label: 'Recipient',
                    displayValue: 'bc1qexample...9x0a',
                  ),
                ],
              )
            : null,
        onBroadcast: _reviewing ? () {} : null,
      ),
    ),
  );
}
