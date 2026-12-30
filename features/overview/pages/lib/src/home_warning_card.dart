import 'package:bull_ui/bull_ui.dart'
    show BullShapesX, BullSizes, BullThemeX, BullTypographyX, Gap;
import 'package:material_ui/material_ui.dart';

/// A Home warning, [BullSizes.homeCard] tall like the other Home cards.
///
/// The text wraps and is never cut or shrunk: it grows the card only when the
/// user's text size or a long translation needs more than [BullSizes.homeCard].
/// The Home carousel stretches every page to its tallest card.
class HomeWarningCard extends StatelessWidget {
  const HomeWarningCard({
    super.key,
    required this.title,
    required this.description,
    this.onTap,
  });

  final String title;
  final String description;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final radius = BorderRadius.circular(context.bullShapes.card);
    final card = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BullSizes.homeCard),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: radius,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 10, 8),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, size: 22, color: colors.error),
                    const Gap(12),
                    Expanded(child: _text(context)),
                    if (onTap != null) ...[
                      const Gap(6),
                      Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: colors.textMuted,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      label: '$title\n$description',
      onTap: onTap,
      excludeSemantics: true,
      child: card,
    );
  }

  Widget _text(BuildContext context) {
    final colors = context.bull;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: context.bullType.body.copyWith(
            color: colors.error,
            fontWeight: FontWeight.w600,
          ),
        ),
        const Gap(2),
        Text(
          description,
          style: context.bullType.caption.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
