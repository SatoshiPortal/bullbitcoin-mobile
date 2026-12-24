import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:onboarding_pages/onboarding_pages.dart'
    show OnboardingRecoverOptionsPage;
import 'package:material_ui/material_ui.dart';

class OnboardingRecoverOptionsFrame extends StatelessWidget {
  const OnboardingRecoverOptionsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => OnboardingRecoverOptionsPage(
      title: 'Restore your wallet',
      encryptedBackupTitle: 'Encrypted vault',
      physicalBackupTitle: 'Recovery phrase',
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'start-onboarding'),
      onEncryptedBackup: () {},
      onPhysicalBackup: () =>
          AtlasLink.open(context, 'start-physical-recovery'),
    ),
  );
}
