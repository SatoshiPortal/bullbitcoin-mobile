import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:silent_pages/silent_pages.dart'
    show SpHeaderValidationDisplay, SpHeaderValidationPage;
import 'package:material_ui/material_ui.dart';

class SpHeaderValidationFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpHeaderValidationFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'tools-sp-wallet-detail',
    builder: (context) => switch (AtlasFixtureVariants.of(context, entry.id)) {
      'invalid-chain' => SpHeaderValidationPage(
        status: SpHeaderValidationDisplay.invalidChain,
        progress: 0,
        currentBlock: null,
        totalBlock: null,
        onOpenSettings: () => AtlasLink.open(context, 'tools-sp-settings'),
      ),
      'failed' => SpHeaderValidationPage(
        status: SpHeaderValidationDisplay.failed,
        progress: spDemoHeaderProgress,
        currentBlock: spDemoHeaderCurrent,
        totalBlock: spDemoTip,
        onOpenSettings: () => AtlasLink.open(context, 'tools-sp-settings'),
      ),
      _ => SpHeaderValidationPage(
        status: SpHeaderValidationDisplay.syncingHeaders,
        progress: spDemoHeaderProgress,
        currentBlock: spDemoHeaderCurrent,
        totalBlock: spDemoTip,
        onOpenSettings: () => AtlasLink.open(context, 'tools-sp-settings'),
      ),
    },
  );
}
