import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:scanning_pages/scanning_pages.dart' show NfcSessionPolling;
import 'package:send_pages/send_pages.dart' show BroadcastScanNfcPage;
import 'package:material_ui/material_ui.dart';

class SendBroadcastScanNfcFrame extends StatelessWidget {
  const SendBroadcastScanNfcFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => BroadcastScanNfcPage(
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'send-broadcast'),
      scanner: const NfcSessionPolling(),
    ),
  );
}
