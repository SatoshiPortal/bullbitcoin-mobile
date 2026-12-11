import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullFadingLinearProgress, BullTopBar;
import 'package:material_ui/material_ui.dart';

class OnboardingPhysicalRecoveryPage extends StatelessWidget {
  const OnboardingPhysicalRecoveryPage({
    super.key,
    required this.title,
    required this.onBack,
    required this.busy,
    required this.entryForm,
    this.setupScene,
  });

  final String title;
  final VoidCallback onBack;
  final bool busy;

  /// Owned by the caller, including secret entry and its privacy protections.
  final Widget entryForm;
  final Widget? setupScene;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      ExcludeSemantics(
        excluding: setupScene != null,
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: context.appColors.primary,
            flexibleSpace: BullTopBar(title: title, onBack: onBack),
            automaticallyImplyLeading: false,
            forceMaterialTransparency: true,
          ),
          body: Column(
            children: [
              BullFadingLinearProgress(
                trigger: busy,
                backgroundColor: Theme.of(context).colorScheme.surface,
                foregroundColor: Theme.of(context).colorScheme.primary,
                height: 2.0,
              ),
              Expanded(
                child: SafeArea(
                  // The caller's form owns its own scroll and keyboard.
                  child: IgnorePointer(
                    ignoring: busy,
                    child: Opacity(opacity: busy ? 0.5 : 1.0, child: entryForm),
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
