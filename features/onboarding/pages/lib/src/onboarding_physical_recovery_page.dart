import 'package:bull_ui/bull_ui.dart'
    show BullFadingLinearProgress, BullThemeX, BullTopBar;
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/onboarding_localizations.dart';

class OnboardingPhysicalRecoveryPage extends StatelessWidget {
  const OnboardingPhysicalRecoveryPage({
    super.key,
    required this.onBack,
    required this.busy,
    required this.entryForm,
    this.setupScene,
  });

  final VoidCallback onBack;
  final bool busy;

  /// Owned by the caller, including secret entry and its privacy protections.
  final Widget entryForm;
  final Widget? setupScene;

  @override
  Widget build(BuildContext context) {
    final title = OnboardingLocalizations.of(context).onboardingRecoverWallet;
    return Stack(
      children: [
        ExcludeSemantics(
          excluding: setupScene != null,
          child: Scaffold(
            appBar: AppBar(
              backgroundColor: context.bull.primary,
              flexibleSpace: BullTopBar(title: title, onBack: onBack),
              automaticallyImplyLeading: false,
              forceMaterialTransparency: true,
            ),
            body: Column(
              children: [
                BullFadingLinearProgress(trigger: busy),
                Expanded(
                  child: SafeArea(
                    // The caller's form owns its own scroll and keyboard.
                    child: IgnorePointer(
                      ignoring: busy,
                      child: Opacity(
                        opacity: busy ? 0.5 : 1.0,
                        child: entryForm,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (setupScene case final scene?) Positioned.fill(child: scene),
      ],
    );
  }
}
