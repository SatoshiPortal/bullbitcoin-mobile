import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class SpScanFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpScanFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SpScanPage(
      title: 'Scan',
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'tools-sp-wallet-detail'),
      autoScan: (
        isEnabled: false,
        label: 'Automatic scanning is off, so you start each scan.',
      ),
      content: SpScanStartSection(
        minBirthday: 899000,
        tip: 900001,
        ticks: const [(height: 899000, label: 'Earliest')],
        prompt: 'Choose where to start scanning. Earlier means a longer scan; pick after the wallet first received funds.',
        heightLabel: 'Block height',
        startLabel: (height) => 'Start scan from $height',
        // No real scanner in the fixture.
        onStart: (_) {},
      ),
    ),
  );
}
