import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_identifier_actions.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/send_demo.dart';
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
  String? _activeVariant;
  bool? _matchesFixture;

  static BroadcastReviewIdentifier _identifier(
    String label,
    String value, {
    String? detail,
    bool transactionId = false,
  }) => (
    label: label,
    value: value,
    detail: detail,
    isTransactionId: transactionId,
    onShare: () {},
    onExplore: transactionId ? null : atlasIdentifierExplorer,
  );

  static BroadcastReviewDetails _details(DemoSendReviewMoney money) => (
    transactionId: _identifier(
      'Transaction ID',
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
      transactionId: true,
    ),
    source: null,
    inputs: [
      _identifier('Input 1', sendDemoInputAddress, detail: money.sats(150000)),
    ],
    recipients: [
      _identifier('To 1', sendDemoBitcoinAddress, detail: money.sats(125000)),
    ],
    change: _identifier(
      'Change',
      sendDemoChangeAddress,
      detail: money.sats(24518),
    ),
    rate: (label: 'Fee rate', value: '2.1 sat/vB'),
    fees: (
      label: 'Fees',
      value: money.sats(482, debit: true),
      unavailable: 'Unknown',
      sheetTitle: 'Fee details',
      networkFeesLabel: 'Network fees',
      totalFeesLabel: 'Total fees',
      explanation: 'Fee amounts shown are for this payment.',
    ),
    totalDebited: (
      label: 'Total debit',
      value: money.sats(125482, debit: true),
    ),
    unknown: 'Unknown',
    copiedMessage: 'Copied to clipboard',
    shareLabel: 'Share',
    explorerLabel: 'View in explorer',
  );

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, widget.entry.id);
      if (_activeVariant != variant) {
        _activeVariant = variant;
        _matchesFixture = null;
      }
      return StatefulBuilder(
        key: ValueKey(variant),
        builder: (context, setPageState) {
          final money = DemoSendReviewMoney(context);
          final success = variant == 'success';
          final reviewing =
              !success && (_matchesFixture ?? variant == 'review');
          return BroadcastSignedTxPage(
            title: 'Broadcast signed transaction',
            pasteHint: 'Paste a PSBT or transaction HEX',
            cameraLabel: 'Camera',
            nfcLabel: 'NFC',
            pushTxLabel: 'PushTx',
            broadcastLabel: 'Broadcast',
            doneLabel: 'Done',
            onBack: () =>
                AtlasLink.back(context, fallbackEntryId: 'send-payment'),
            onPaste: (value) => setPageState(
              () => _matchesFixture = value.trim() == sendDemoSignedTransaction,
            ),
            onCamera: () {
              setPageState(() => _matchesFixture = null);
              AtlasLink.open(context, 'send-broadcast-scan-qr');
            },
            onNfc: () => NfcSessionSheet.show(
              context,
              title:
                  'Tap your Coldcard to receive the signed transaction via NFC',
              scanner: const NfcSessionPolling(),
            ),
            onScanPushTx: () =>
                AtlasLink.open(context, 'send-broadcast-scan-nfc'),
            onDone: () => context.go(AtlasLink.locationOf('home-wallet')),
            successImage: success ? BullBrandAssets.success : null,
            error: _matchesFixture == false ? sendDemoInvalidTransaction : null,
            review: reviewing
                ? BroadcastTransactionReview(
                    hero: (
                      amount: money.hero(125000),
                      unit: money.unit.code.toUpperCase(),
                      unitTooltip: money.unitTooltip,
                      onUnitTap: money.toggleUnit,
                      sign: money.hidden
                          ? BullAmountSign.none
                          : BullAmountSign.debit,
                      fiat: null,
                      status: null,
                    ),
                    details: _details(money),
                  )
                : null,
            onBroadcast: () {},
          );
        },
      );
    },
  );
}
