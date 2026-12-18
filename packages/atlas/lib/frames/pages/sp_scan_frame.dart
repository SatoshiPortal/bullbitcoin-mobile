import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/pages.dart';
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
        title: 'Scan',
        autoScan: (
          isEnabled: demo.silentAutoScan,
          label: demo.silentAutoScan
              ? 'Automatic scanning is on'
              : 'Automatic scanning is off, so you start each scan.',
        ),
        content: demo.silentHasScanned
            ? SpScanStatusSection(
                kind: SpScanStatusKind.resume,
                title: '${spDemoTip - spDemoLastScanned} blocks behind',
                detail: '~8 hours',
                actionLabel: 'Start scan',
                onAction: () {},
              )
            : SpScanStartSection(
                minBirthday: spDemoMinBirthday,
                tip: spDemoTip,
                ticks: spDemoScanTicks,
                prompt: 'Choose where to start scanning. Earlier means a longer scan; pick after the wallet first received funds.',
                heightLabel: 'Block height',
                startLabel: (height) => 'Start scan from $height',
                // No real scanner in the fixture.
                onStart: (_) {},
              ),
      );
    },
  );
}
