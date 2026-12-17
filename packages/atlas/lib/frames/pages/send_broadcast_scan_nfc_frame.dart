import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class SendBroadcastScanNfcFrame extends StatelessWidget {
  const SendBroadcastScanNfcFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => BroadcastScanNfcPage(
      title: 'NFC',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'send-broadcast'),
      scanner: const TickerMode(enabled: false, child: NfcSessionPolling()),
    ),
  );
}
