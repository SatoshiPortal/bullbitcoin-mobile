import 'package:bull_ui/pages.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onboarding/src/onboarding_l10n.dart';
import 'package:onboarding/src/onboarding_navigation.dart';

class OnboardingRecoverOptions extends StatelessWidget {
  const OnboardingRecoverOptions({
    super.key,
    required this.encryptedBackupIcon,
    required this.physicalBackupIcon,
  });

  final ImageProvider encryptedBackupIcon;
  final ImageProvider physicalBackupIcon;

  @override
  Widget build(BuildContext context) => OnboardingRecoverOptionsView(
    title: context.loc.onboardingRecoverYourWallet,
    encryptedBackupIcon: Image(image: encryptedBackupIcon, fit: .contain),
    encryptedBackupTitle: context.loc.onboardingEncryptedVault,
    encryptedBackupDescription: context.loc.onboardingEncryptedVaultDescription,
    physicalBackupIcon: Image(image: physicalBackupIcon, fit: .contain),
    physicalBackupTitle: context.loc.onboardingPhysicalBackup,
    physicalBackupDescription: context.loc.onboardingPhysicalBackupDescription,
    onBack: () => context.pop(),
    onEncryptedBackup: () =>
        RecoverBullFeature.open(context, RecoverBullFlow.recoverVault),
    onPhysicalBackup: () => OnboardingNavigation.openPhysicalRecovery(context),
  );
}
