import 'package:bull_ui/app_theme.dart';
import 'package:wizard/src/wizard_localizations_context.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart' show BullText, BullTypographyX, Gap;

/// Page 1 of the wizard — splash-style welcome that mirrors
/// `OnboardingSplash` visually. Renders only the centered content; the
/// red + patterned background is painted behind the whole `Scaffold`
/// body by `WizardScreen` so it extends under the dots + Next button.
class WelcomeStep extends StatelessWidget {
  const WelcomeStep({required this.logo, this.logoWidget, super.key});

  final ImageProvider logo;
  final Widget? logoWidget;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          const Spacer(flex: 2),
          logoWidget ?? Image(image: logo, height: 127),
          const Gap(36),
          BullText(
            context.loc.onboardingBullBitcoin,
            style: TextStyle(
              fontFamily: context.bullType.display.fontFamily,
              fontSize: 40, // Brand wordmark: a layout size, not a role (bull-ui-check allowlist).
              fontWeight: FontWeight.w500,
              color: context.appColors.onPrimaryFixed,
              height: 1,
            ),
          ),
          const Gap(8),
          BullText(
            context.loc.onboardingOwnYourMoney,
            style: TextStyle(
              fontFamily: context.bullType.display.fontFamily,
              fontSize: 34, // Brand wordmark: a layout size, not a role (bull-ui-check allowlist).
              fontWeight: FontWeight.w500,
              color: context.appColors.onTertiary,
              height: 1,
            ),
          ),
          const Spacer(flex: 2),
        ],
      ),
    );
  }
}
