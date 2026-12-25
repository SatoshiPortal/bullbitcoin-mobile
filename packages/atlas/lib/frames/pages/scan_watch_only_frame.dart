import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/viewer/atlas_qr_preview.dart';
import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ScanWatchOnlyPage;
import 'package:material_ui/material_ui.dart';

class ScanWatchOnlyFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ScanWatchOnlyFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ScanWatchOnlyPage(
      // The native ZXing reader is not part of the atlas.
      scanner: AtlasQrPreview(
        preview: ColoredBox(color: context.bull.onSurfaceFixed),
      ),
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'import-watch-only'),
    ),
  );
}
