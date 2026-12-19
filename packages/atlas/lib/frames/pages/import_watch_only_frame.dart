import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ImportWatchOnlyFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportWatchOnlyFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _WatchOnlyFixture(),
  );
}

class _WatchOnlyFixture extends StatefulWidget {
  const _WatchOnlyFixture();

  @override
  State<_WatchOnlyFixture> createState() => _WatchOnlyFixtureState();
}

class _WatchOnlyFixtureState extends State<_WatchOnlyFixture> {
  bool _pasteAttempted = false;

  @override
  Widget build(BuildContext context) => ImportWatchOnlyPage(
    title: 'Watch-only',
    inputTitle: 'Public key or descriptor',
    pasteHint: 'Paste xpub, ypub, zpub or descriptor',
    scanLabel: 'Scan QR',
    input: '',
    error: _pasteAttempted ? 'The atlas does not import clipboard data.' : null,
    submitLabel: 'Add wallet',
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'import-home'),
    onScan: () => AtlasLink.open(context, 'import-watch-only-scan'),
    // Never retain, parse or render the user's clipboard value in the atlas.
    onPaste: (_) => setState(() => _pasteAttempted = true),
    onClear: () => setState(() => _pasteAttempted = false),
    onSubmit: null,
  );
}
