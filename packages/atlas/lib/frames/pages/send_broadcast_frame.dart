import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_identifier_actions.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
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
  bool _broadcasted = false;

  static BroadcastReviewIdentifier _identifier(
    BuildContext context,
    String label,
    String value, {
    String? detail,
    bool transactionId = false,
  }) => (
    label: label,
    value: value,
    detail: detail,
    isTransactionId: transactionId,
    onShare: atlasIdentifierShare(context, value),
    onExplore: transactionId
        ? null
        : atlasIdentifierExplorer(context, value, transactionId: false),
  );

  static BroadcastReviewDetails _details(BuildContext context) => (
    transactionId: _identifier(
      context,
      'Transaction ID',
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
      transactionId: true,
    ),
    source: null,
    inputs: [
      _identifier(
        context,
        'Input 1',
        'bc1qsampleinputyqt8zesr4fku7s',
        detail: '150,000 sats',
      ),
    ],
    recipients: [
      _identifier(
        context,
        'To 1',
        'bc1qsamplerecipientyqzx4ax9x0a',
        detail: '125,000 sats',
      ),
    ],
    change: _identifier(
      context,
      'Change',
      'bc1qsamplechangeyqt8g5xr4fku7s',
      detail: '24,518 sats',
    ),
    rate: (label: 'Fee rate', value: '2.1 sat/vB'),
    fees: (
      label: 'Fees',
      value: '−482 sats',
      unavailable: 'Unknown',
      sheetTitle: 'Fee details',
      networkFeesLabel: 'Network fees',
      totalFeesLabel: 'Total fees',
      explanation: 'Fee amounts shown are for this payment.',
    ),
    totalDebited: (label: 'Total debit', value: '−125,482 sats'),
    unknown: 'Unknown',
    copiedMessage: 'Copied to clipboard',
    shareLabel: 'Share',
    explorerLabel: 'View in explorer',
  );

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
        onCamera: () {
          setPageState(() => _reviewing = false);
          AtlasLink.open(context, 'send-broadcast-scan-qr');
        },
        onNfc: () => NfcSessionSheet.show(
          context,
          title: 'Tap your Coldcard to receive the signed transaction via NFC',
          scanner: const NfcSessionPolling(),
        ),
        onScanPushTx: () => AtlasLink.open(context, 'send-broadcast-scan-nfc'),
        onDone: () => context.go(AtlasLink.locationOf('home-wallet')),
        successImage: _broadcasted ? BullBrandAssets.success : null,
        review: _reviewing && !_broadcasted
            ? BroadcastTransactionReview(
                hero: (
                  amount: _showBtc ? '0.00125' : '125,000',
                  unit: _showBtc ? 'BTC' : 'SATS',
                  unitTooltip: _showBtc
                      ? 'Show this amount in sats'
                      : 'Show this amount in BTC',
                  onUnitTap: () => setPageState(() => _showBtc = !_showBtc),
                  sign: BullAmountSign.debit,
                  fiat: null,
                  status: null,
                ),
                details: _details(context),
              )
            : null,
        onBroadcast: () => setPageState(() => _broadcasted = true),
      ),
    ),
  );
}
