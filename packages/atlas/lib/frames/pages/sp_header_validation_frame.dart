import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class SpHeaderValidationFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpHeaderValidationFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SpHeaderValidationView(
      title: 'Header validation',
      status: 'Syncing headers',
      description: 'Bitcoin headers and transaction inclusion proofs are being verified. Payments remain in Verifying until this process completes.',
      failed: false,
      progress: 0.86,
      progressLabel: 'Block 899860 / 900000',
      percentLabel: '86%',
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'tools-sp-wallet-detail'),
    ),
  );
}
