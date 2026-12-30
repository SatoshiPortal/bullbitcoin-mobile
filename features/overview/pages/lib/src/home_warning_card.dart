import 'package:bull_ui/bull_ui.dart'
    show BullShapesX, BullSizes, BullThemeX, BullTypographyX, Gap;
import 'package:material_ui/material_ui.dart';

/// A Home warning, always exactly [BullSizes.homeCard] tall.
///
/// The text wraps at the card's width and is never cut; if it needs more
/// height than the card has, it is scaled down to fit.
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
    final card = SizedBox(
      height: BullSizes.homeCard,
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
    return LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: SizedBox(
          width: constraints.maxWidth,
          child: Column(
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
          ),
        ),
      ),
    );
  }
}
