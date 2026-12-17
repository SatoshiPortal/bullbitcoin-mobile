import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SendBroadcastScanQrFrame extends StatelessWidget {
  const SendBroadcastScanQrFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => BroadcastScanQrPage(
      scanner: ColoredBox(color: context.bull.scrim),
      closeIcon: broadcastQrCloseIcon,
      closeLabel: MaterialLocalizations.of(context).closeButtonTooltip,
      onClose: () => AtlasLink.back(context, fallbackEntryId: 'send-broadcast'),
      progress: '2 / 5',
    ),
  );
}
