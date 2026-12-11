import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class SendBroadcastFrame extends StatelessWidget {
  const SendBroadcastFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _BroadcastFixture(),
  );
}

class _BroadcastFixture extends StatelessWidget {
  const _BroadcastFixture();

  @override
  Widget build(BuildContext context) => BroadcastSignedTxPage(
    title: 'Broadcast signed transaction',
    pasteHint: 'Paste a PSBT or transaction HEX',
    cameraLabel: 'Camera',
    nfcLabel: 'NFC',
    pushTxLabel: 'PushTx',
    broadcastLabel: 'Broadcast',
    doneLabel: 'Done',
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'send-payment'),
    onPaste: (_) {},
    onCamera: () => AtlasLink.open(context, 'send-broadcast-scan-qr'),
    // This action opens a native NFC sheet, not the PushTx scan route.
    onNfc: null,
    onScanPushTx: () => AtlasLink.open(context, 'send-broadcast-scan-nfc'),
    onDone: () => AtlasLink.back(context),
  );
}
