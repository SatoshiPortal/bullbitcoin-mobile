import 'package:bull_ui/bull_ui.dart' show BullButton, BullLaunchShell;
import 'package:material_ui/material_ui.dart';
import 'package:wizard/src/wizard_localizations_context.dart';

/// `w-welcome`: the brand splash opening the wizard. [logo] is the seven-tap
/// superuser control wrapping the brand glyph.
class WelcomeStep extends StatelessWidget {
  const WelcomeStep({
    super.key,
    required this.logo,
    required this.onGetStarted,
  });

  final Widget logo;
  final VoidCallback onGetStarted;

  @override
  Widget build(BuildContext context) => BullLaunchShell(
    logo: logo,
    headline: context.loc.onboardingOwnYourMoney,
    footer: BullButton.primary(
      label: context.loc.getStartedButton,
      uppercase: true,
      onPressed: onGetStarted,
    ),
  );
}
