import 'package:bull_ui/bull_ui.dart';

/// A choice of a flow page that opens the next step: a [BullBorderedTile]
/// with its [title], an optional muted [description] and a chevron, named as
/// one button.
Widget flowOption(
  BuildContext context, {
  required String title,
  String? description,
  required VoidCallback onTap,
}) {
  final colors = context.bull;
  return Semantics(
    button: true,
    label: title,
    value: description,
    excludeSemantics: true,
    onTap: onTap,
    child: BullBorderedTile(
      onTap: onTap,
      padding: const EdgeInsets.all(BullSpacing.md),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BullText(title, role: BullTextRole.subtitle),
                if (description != null) ...[
                  const Gap(BullSpacing.xxs),
                  BullText(
                    description,
                    role: BullTextRole.label,
                    color: colors.textMuted,
                  ),
                ],
              ],
            ),
          ),
          const Gap(BullSpacing.sm),
          BullIcon(BullIcons.chevronRight, color: colors.textMuted),
        ],
      ),
    ),
  );
}
