import 'package:bull_ui/bull_ui.dart'
    show BullBackupOptionCard, BullTopBar, Gap;
import 'package:material_ui/material_ui.dart';

class OnboardingRecoverOptionsPage extends StatelessWidget {
  const OnboardingRecoverOptionsPage({
    super.key,
    required this.title,
    required this.encryptedBackupTitle,
    required this.encryptedBackupDescription,
    required this.encryptedBackupIcon,
    required this.physicalBackupTitle,
    required this.physicalBackupDescription,
    required this.physicalBackupIcon,
    required this.onBack,
    required this.onEncryptedBackup,
    required this.onPhysicalBackup,
  });

  final String title;
  final String encryptedBackupTitle;
  final String encryptedBackupDescription;
  final Widget encryptedBackupIcon;
  final String physicalBackupTitle;
  final String physicalBackupDescription;
  final Widget physicalBackupIcon;
  final VoidCallback onBack;
  final VoidCallback onEncryptedBackup;
  final VoidCallback onPhysicalBackup;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(onBack: onBack, title: title),
    ),
    body: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          const Gap(16),
          BullBackupOptionCard(
            icon: encryptedBackupIcon,
            title: encryptedBackupTitle,
            description: encryptedBackupDescription,
            onTap: onEncryptedBackup,
          ),
          const Gap(16),
          BullBackupOptionCard(
            icon: physicalBackupIcon,
            title: physicalBackupTitle,
            description: physicalBackupDescription,
            onTap: onPhysicalBackup,
          ),
        ],
      ),
    ),
  );
}
