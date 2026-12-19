import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullText, BullThemeX;
import 'package:material_ui/material_ui.dart';

class ScanWatchOnlyFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ScanWatchOnlyFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _ScannerFixture(),
  );
}

class _ScannerFixture extends StatelessWidget {
  const _ScannerFixture();

  @override
  Widget build(BuildContext context) => ScanWatchOnlyPage(
    title: 'Scan QR',
    scanner: Center(
      child: BullText(
        'Camera preview unavailable in the atlas.',
        color: context.bull.surfaceFixed,
      ),
    ),
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'import-watch-only'),
  );
}
