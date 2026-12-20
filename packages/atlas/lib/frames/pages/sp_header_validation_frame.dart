import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/bull_ui.dart' show BullStatusTone;
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class SpHeaderValidationFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpHeaderValidationFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'tools-sp-wallet-detail',
    builder: (context) => SpHeaderValidationPage(
      title: 'Header validation',
      status: spDemoHeaderStatus,
      tone: BullStatusTone.warning,
      description: 'Bitcoin headers and transaction inclusion proofs are being verified. Payments remain in Verifying until this process completes.',
      progress: spDemoHeaderProgress,
      progressLabel: spDemoHeaderProgressLabel,
      percentLabel: spDemoHeaderPercent,
      actionLabel: 'Server settings',
      onAction: () => AtlasLink.open(context, 'tools-sp-settings'),
    ),
  );
}
