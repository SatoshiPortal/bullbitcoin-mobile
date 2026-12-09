import 'package:bull_ui/app_theme.dart';
import 'package:onboarding/src/onboarding_l10n.dart';
import 'package:onboarding/src/onboarding_navigation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton;

class RecoverWalletButton extends StatelessWidget {
  const RecoverWalletButton({super.key});

  @override
  Widget build(BuildContext context) {
    // On the teal splash: a white outline.
    return BullButton.big(
      outlined: true,
      bgColor: context.appColors.transparent,
      textColor: context.appColors.onPrimaryFixed,
      borderColor: context.appColors.onPrimaryFixed,
      label: context.loc.onboardingRecoverWalletButton,
      iconData: Icons.history_edu,
      onPressed: () => context.goNamed(OnboardingRoute.recoverOptions.name),
    );
  }
}
