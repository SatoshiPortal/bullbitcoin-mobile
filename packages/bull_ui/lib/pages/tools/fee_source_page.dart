import 'package:bull_ui/bull_ui.dart';

/// Chooses where the suggested Bitcoin network fees come from: a muted intro
/// line, then a hairline single-select list with a check on the source in use.
class FeeSourcePage extends StatelessWidget {
  const FeeSourcePage({
    super.key,
    required this.title,
    required this.onBack,
    required this.busy,
    required this.options,
    this.error,
    this.caption,
  });

  final String title;
  final VoidCallback onBack;
  final bool busy;
  final List<
    ({String label, String description, bool selected, VoidCallback? onTap})
  >
  options;
  final Widget? error;
  final String? caption;

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack,
    progress: busy ? const Center(child: BullLoader.small()) : null,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (caption case final copy?) ...[
          BullText(
            copy,
            role: BullTextRole.body,
            color: context.bull.textMuted,
          ),
          const Gap(BullSpacing.md),
        ],
        BullListGroup(
          children: [for (final option in options) _row(context, option)],
        ),
        if (error case final widget?) ...[const Gap(BullSpacing.md), widget],
      ],
    ),
  );

  Widget _row(
    BuildContext context,
    ({String label, String description, bool selected, VoidCallback? onTap})
    option,
  ) {
    final (:label, :description, :selected, :onTap) = option;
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
      child: BullListRow(
        title: label,
        subtitle: description,
        density: BullListRowDensity.tall,
        onTap: onTap,
        showChevron: false,
        trailing: selected
            ? BullGlyph(BullGlyphShape.check, size: 18, color: colors.text)
            : null,
      ),
    );
  }
}
