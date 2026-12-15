import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/data_display/bull_options_tag.dart';
import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/data_display/bull_text.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/src/layout/gap.dart';

/// A tappable option card with icon, title, description and optional tag.
///
/// By default it navigates: a trailing arrow. Give [selected] to make it one
/// choice of a mutually exclusive group instead: the trailing mark becomes a
/// ring or a check, the border follows the choice, and the card is exposed to
/// assistive technologies as a selected or unselected button of that group.
class BullBackupOptionCard extends StatelessWidget {
  const BullBackupOptionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.tag,
    this.selected,
    required this.onTap,
  });

  /// Leading icon widget (rendered in a 40x40 box).
  final Widget icon;

  /// The option title.
  final String title;

  /// Supporting description (up to 3 lines).
  final String description;

  /// Optional tag rendered as a [BullOptionsTag].
  final String? tag;

  /// Null for a navigation card. A value makes the card a choice: true when it
  /// is the chosen one.
  final bool? selected;

  /// Tap callback.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final choice = selected;
    final chosen = choice ?? false;
    final card = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: chosen
              ? colors.surfaceContainerHighest
              : colors.cardBackground,
          border: Border.all(
            width: chosen ? 2 : 1,
            color: chosen ? colors.primary : colors.outlineVariant,
          ),
          boxShadow: choice == null
              ? [BoxShadow(color: colors.border, offset: const Offset(0, 2))]
              : null,
          borderRadius: BorderRadius.circular(context.bullShapes.card),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 6,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 40, height: 40, child: icon),
                  const Gap(12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        BullText(
                          title,
                          style: context.bullType.subtitle.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const Gap(10),
                        BullText(
                          description,
                          style: context.bullType.label
                              .copyWith(fontWeight: FontWeight.w400)
                              .copyWith(color: colors.textMuted),
                          maxLines: 3,
                        ),
                        const Gap(10),
                        if (tag != null) BullOptionsTag(text: tag!),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Gap(8),
            SizedBox(
              width: 24,
              height: 24,
              child: switch (choice) {
                null => Icon(Icons.arrow_forward, color: colors.onSurface),
                true => BullIcon(BullIcons.checkCircle, color: colors.primary),
                false => DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(width: 2, color: colors.outline),
                  ),
                ),
              },
            ),
          ],
        ),
      ),
    );
    return Semantics(
      container: true,
      button: true,
      selected: choice,
      inMutuallyExclusiveGroup: choice != null,
      onTap: onTap,
      label: [title, description, ?tag].join('\n'),
      child: ExcludeSemantics(child: card),
    );
  }
}
