import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class OnboardingRecoverOptionsFrame extends StatelessWidget {
  const OnboardingRecoverOptionsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => OnboardingRecoverOptionsView(
      title: 'Recover your wallet',
      encryptedBackupTitle: 'Encrypted vault',
      encryptedBackupDescription:
          'Recover your backup via cloud using your PIN.',
      encryptedBackupIcon: const Icon(Icons.lock_outline),
      physicalBackupTitle: 'Physical backup',
      physicalBackupDescription: 'Recover your wallet via 12 words.',
      physicalBackupIcon: const Icon(Icons.description_outlined),
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'start-onboarding'),
      onEncryptedBackup: () {},
      onPhysicalBackup: () =>
          AtlasLink.open(context, 'start-physical-recovery'),
    ),
  );
}
