import 'package:bull_ui/bull_ui.dart';

class FeeSourcePage extends StatelessWidget {
  const FeeSourcePage({
    super.key,
    required this.title,
    required this.onBack,
    required this.busy,
    required this.options,
    this.error,
  });

  final String title;
  final VoidCallback onBack;
  final bool busy;
  final List<
    ({
      String label,
      String description,
      IconData icon,
      bool selected,
      VoidCallback? onTap,
    })
  >
  options;
  final Widget? error;

  @override
  Widget build(BuildContext context) => BullScaffold(
    body: SafeArea(
      child: Column(
        children: [
          BullTopBar(title: title, onBack: onBack),
          BullFadingLinearProgress(trigger: busy),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(BullSpacing.md),
              children: [
                for (final option in options) ...[
                  _row(context, option),
                  const Gap(BullSpacing.sm),
                ],
                ?error,
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _row(
    BuildContext context,
    ({
      String label,
      String description,
      IconData icon,
      bool selected,
      VoidCallback? onTap,
    })
    option,
  ) {
    final (:label, :description, :icon, :selected, :onTap) = option;
    final colors = context.bull;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: label,
      hint: description,
      button: true,
      enabled: onTap != null,
      focusable: onTap != null,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      onTap: onTap,
      child: BullBorderedTile(
        onTap: onTap,
        backgroundColor: selected ? colors.surfaceContainer : null,
        padding: const EdgeInsets.all(BullSpacing.md),
        child: Row(
          children: [
            BullIcon(icon, color: selected ? colors.primary : colors.onSurface),
            const Gap(BullSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BullText(label, role: BullTextRole.subtitle),
                  const Gap(BullSpacing.xxs),
                  BullText(
                    description,
                    role: BullTextRole.label,
                    color: colors.textMuted,
                  ),
                ],
              ),
            ),
            const Gap(BullSpacing.sm),
            SizedBox(
              width: BullSpacing.lg,
              child: selected
                  ? BullIcon(BullIcons.check, color: colors.primary)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
