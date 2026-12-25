import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/viewer/atlas_mnemonic_entry.dart';
import 'package:onboarding_pages/onboarding_pages.dart'
    show OnboardingPhysicalRecoveryPage;
import 'package:material_ui/material_ui.dart';

class OnboardingPhysicalRecoveryFrame extends StatelessWidget {
  const OnboardingPhysicalRecoveryFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => OnboardingPhysicalRecoveryPage(
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'start-onboarding'),
      busy: false,
      entryForm: AtlasMnemonicEntry(onContinue: () {}),
    ),
  );
}
