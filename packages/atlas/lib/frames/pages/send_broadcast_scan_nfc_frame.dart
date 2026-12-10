import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SendBroadcastScanNfcFrame extends StatelessWidget {
  const SendBroadcastScanNfcFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: (_) => const _NfcFixture());
}

class _NfcFixture extends StatelessWidget {
  const _NfcFixture();

  @override
  Widget build(BuildContext context) => BroadcastScanNfcView(
    title: 'NFC',
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'send-broadcast'),
    scanner: Center(
      child: SizedBox.square(
        dimension: 250,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.nfc, size: 64, color: context.bull.primary),
            const Gap(16),
            const Text('Waiting for an NFC tag'),
          ],
        ),
      ),
    ),
  );
}
