import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:silent_pages/silent_pages.dart'
    show SpScanPage, SpScanStartSection, SpScanStatusSection;
import 'package:material_ui/material_ui.dart';

class SpScanFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpScanFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'tools-sp-wallet-detail',
    builder: (context) {
      final demo = AtlasWalletScope.of(context);
      return SpScanPage(
        autoScanEnabled: demo.silentAutoScan,
        content: demo.silentHasScanned
            ? SpScanStatusSection.resume(
                isInterrupted: false,
                blocksBehind: spDemoBlocksBehind,
                onScan: () {},
              )
            : SpScanStartSection(
                minBirthday: spDemoMinBirthday,
                tip: spDemoTip,
                // No real scanner in the fixture.
                onStart: (_) {},
              ),
      );
    },
  );
}
