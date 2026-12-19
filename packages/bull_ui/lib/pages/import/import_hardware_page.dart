import 'package:bull_ui/bull_ui.dart';

typedef ImportHardwareActionData = ({
  String label,
  IconData? icon,
  VoidCallback onPressed,
});

/// One hardware device's import screen (`i-hw-coldcard`): what to do on the
/// device, a link to the step-by-step instructions, and the scan actions
/// pinned at the bottom.
class ImportHardwarePage extends StatelessWidget {
  /// The device name, shown in the top bar.
  final String title;
  final String headline;
  final String description;
  final String? warning;
  final String instructionsLabel;
  final VoidCallback onInstructions;
  final ImportHardwareActionData primary;
  final ImportHardwareActionData? secondary;
  final VoidCallback onBack;

  const ImportHardwarePage({
    super.key,
    required this.title,
    required this.headline,
    required this.description,
    required this.instructionsLabel,
    required this.onInstructions,
    required this.primary,
    required this.onBack,
    this.secondary,
    this.warning,
  });

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Gap(BullSpacing.lg),
        // Shown uppercase, announced in its original casing.
        Semantics(
          header: true,
          label: headline,
          child: ExcludeSemantics(
            child: Text(
              headline.toUpperCase(),
              style: context.bullType.pageTitle.copyWith(
                color: context.bull.text,
              ),
            ),
          ),
        ),
        const Gap(BullSpacing.xs),
        Text(
          description,
          style: context.bullType.body.copyWith(color: context.bull.textMuted),
        ),
        if (warning case final warning?) ...[
          const Gap(BullSpacing.md),
          BullNotice(body: warning, tone: BullNoticeTone.warning),
        ],
      ],
    ),
    footer: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: BullTextLink(
            text: instructionsLabel,
            onTap: onInstructions,
            textAlign: TextAlign.center,
          ),
        ),
        const Gap(BullSpacing.xs),
        BullButton.ink(
          label: primary.label,
          iconData: primary.icon,
          iconFirst: true,
          onPressed: primary.onPressed,
        ),
        if (secondary case final action?) ...[
          const Gap(BullSpacing.xs),
          BullButton.secondary(
            label: action.label,
            iconData: action.icon,
            iconFirst: true,
            onPressed: action.onPressed,
          ),
        ],
      ],
    ),
  );
}
