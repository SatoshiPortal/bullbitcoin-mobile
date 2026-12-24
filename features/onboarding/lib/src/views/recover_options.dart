import 'package:onboarding_pages/onboarding_pages.dart'
    show OnboardingRecoverOptionsPage;
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onboarding/src/onboarding_l10n.dart';
import 'package:onboarding/src/onboarding_navigation.dart';

class OnboardingRecoverOptions extends StatelessWidget {
  const OnboardingRecoverOptions({super.key});

  @override
  Widget build(BuildContext context) => OnboardingRecoverOptionsPage(
    title: context.loc.onboardingRestoreYourWallet,
    encryptedBackupTitle: context.loc.onboardingEncryptedVault,
    physicalBackupTitle: context.loc.onboardingRecoveryPhrase,
    onBack: () => context.pop(),
    onEncryptedBackup: () =>
        RecoverBullFeature.open(context, RecoverBullFlow.recoverVault),
    onPhysicalBackup: () => OnboardingNavigation.openPhysicalRecovery(context),
  );
}
