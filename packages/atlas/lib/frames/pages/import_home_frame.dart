import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ImportHomeFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportHomeFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _ImportHomeFixture(),
  );
}

class _ImportHomeFixture extends StatelessWidget {
  const _ImportHomeFixture();

  @override
  Widget build(BuildContext context) => ImportHomePage(
    title: 'Add a new wallet',
    recoveryPhraseTitle: 'Recovery phrase',
    hardwareTitle: 'Hardware wallet',
    watchOnlyTitle: 'Watch-only',
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
    onRecoveryPhrase: () => AtlasLink.open(context, 'import-mnemonic'),
    onHardware: () => AtlasLink.open(context, 'import-hardware'),
    onWatchOnly: () => AtlasLink.open(context, 'import-watch-only'),
  );
}
