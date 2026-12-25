import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/viewer/atlas_qr_preview.dart';
import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:send_pages/send_pages.dart' show BroadcastScanQrPage;
import 'package:material_ui/material_ui.dart';

class SendBroadcastScanQrFrame extends StatelessWidget {
  const SendBroadcastScanQrFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => BroadcastScanQrPage(
      // Flash and gallery belong to the native ZXing reader, not this preview.
      scanner: AtlasQrPreview(
        preview: ColoredBox(color: context.bull.onSurfaceFixed),
      ),
      onClose: () => AtlasLink.back(context, fallbackEntryId: 'send-broadcast'),
      progress: (received: 2, total: 5),
    ),
  );
}
