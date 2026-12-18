import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Uppercase tracked section header with an optional trailing action link
/// (for example "Why we ask" or "Manage").
class BullSectionHeader extends StatelessWidget {
  const BullSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.showDivider = false,
    this.color,
    this.padding = const EdgeInsetsDirectional.only(
      top: BullSpacing.md,
      bottom: BullSpacing.xs,
    ),
  }) : assert(
         (actionLabel == null) == (onAction == null),
         'actionLabel and onAction must be provided together',
       );

  /// Section heading text (rendered visually uppercase while keeping original
  /// text for screen readers).
  final String title;

  /// Optional trailing action text.
  final String? actionLabel;

  /// Callback for the trailing action.
  final VoidCallback? onAction;

  /// Outer padding around the header row.
  final EdgeInsetsGeometry padding;

  /// Draws a hairline rule under the header (prototype `.sec.wsec`).
  final bool showDivider;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final typography = context.bullType;
    final header = Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              label: title,
              excludeSemantics: true,
              child: Text(
                title.toUpperCase(),
                style: typography.eyebrow.copyWith(
                  color: color ?? colors.textMuted,
                ),
              ),
            ),
          ),
          if (actionLabel case final label?)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: colors.primaryText,
                minimumSize: const Size(
                  BullSizes.touchTarget,
                  BullSizes.touchTarget,
                ),
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: BullSpacing.xs,
                ),
                tapTargetSize: MaterialTapTargetSize.padded,
                textStyle: typography.label.copyWith(
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                  decorationColor: colors.primaryText,
                ),
              ),
              child: Text(label),
            ),
        ],
      ),
    );
    if (!showDivider) return header;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: header,
    );
  }
}
