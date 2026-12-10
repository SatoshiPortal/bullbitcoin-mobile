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
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: (_) => const _QrFixture());
}

class _QrFixture extends StatelessWidget {
  const _QrFixture();

  @override
  Widget build(BuildContext context) => BroadcastScanQrPage(
    scanner: ColoredBox(
      color: context.bull.scrim,
      child: Center(
        child: Container(
          width: 224,
          height: 224,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: context.bull.onPrimary),
            borderRadius: BorderRadius.circular(context.bullShapes.card),
          ),
          child: Text(
            'Camera preview',
            style: context.bullType.body.copyWith(
              color: context.bull.onPrimary,
            ),
          ),
        ),
      ),
    ),
    closeIcon: Icons.cancel_outlined,
    closeLabel: 'Close',
    onClose: () => AtlasLink.back(context, fallbackEntryId: 'send-broadcast'),
    progress: '2 / 5',
  );
}
