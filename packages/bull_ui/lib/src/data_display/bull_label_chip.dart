import 'package:bull_ui/src/feedback/bull_fading_linear_progress.dart';
import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// A generic label chip. **Re-implemented** in `bull_ui` (not imported from
/// `features/labels`, which a package may never depend on — acyclic rule).
///
/// String in, optional leading icon (defaults to a sell tag), optional
/// [onRemove] to show a remove affordance. Truncates with ellipsis.
///
/// A removable chip keeps its compact pill and gives the remove control a
/// 48 dp target, named by [removeTooltip], laid over the chip's trailing edge.
/// While [isRemoving], a line runs along the chip's bottom edge and the remove
/// control is disabled. A long press shows [tooltip] (the full label by
/// default), so a cut-off label can always be read in full.
class BullLabelChip extends StatelessWidget {
  const BullLabelChip({
    super.key,
    required this.label,
    this.icon = BullIcons.sell,
    this.onRemove,
    this.removeTooltip,
    this.isRemoving = false,
    this.tooltip,
    this.textStyle,
    this.maxWidth = 200,
  }) : assert(
         onRemove == null || removeTooltip != null,
         'A removable chip needs a translated removeTooltip',
       );

  /// The chip text.
  final String label;

  /// Leading icon glyph.
  final IconData icon;

  /// When set, renders a trailing remove control that calls this.
  final VoidCallback? onRemove;

  /// Translated accessible name of the remove control.
  final String? removeTooltip;

  /// A removal is in progress: shows a progress line and disables remove.
  final bool isRemoving;

  /// Long-press text; [label] when null. Pass the full text when [label] was
  /// shortened before it reached the chip.
  final String? tooltip;

  /// Text style of the label, to match the surrounding rows. Defaults to
  /// [BullTypography.label]; the colour is always the theme's text colour.
  final TextStyle? textStyle;

  /// Maximum chip width before the label ellipsizes.
  final double maxWidth;

  static const double _removeTarget = 48;
  static const double _removeIconSize = 13;
  static const double _trailingPadding = 9;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final onRemove = this.onRemove;
    final radius = BorderRadius.circular(context.bullShapes.chip);
    final pill = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 4, _trailingPadding, 4),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest,
          borderRadius: radius,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            BullIcon(icon, size: 13, color: colors.textMuted),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (textStyle ?? context.bullType.label).copyWith(
                  color: colors.text,
                ),
              ),
            ),
            if (onRemove != null) ...[
              const SizedBox(width: 5),
              BullIcon(
                BullIcons.close,
                size: _removeIconSize,
                color: isRemoving ? colors.border : colors.textMuted,
              ),
            ],
          ],
        ),
      ),
    );
    final progressPill = isRemoving
        ? ClipRRect(
            borderRadius: radius,
            child: Stack(
              children: [
                pill,
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: BullFadingLinearProgress(
                    trigger: true,
                    height: 2,
                    backgroundColor: colors.surfaceContainerHighest,
                    foregroundColor: colors.primary,
                  ),
                ),
              ],
            ),
          )
        : pill;
    // The tooltip repeats visible text, so it stays out of the semantics tree.
    final chip = Tooltip(
      message: tooltip ?? label,
      excludeFromSemantics: true,
      child: progressPill,
    );
    if (onRemove == null) return chip;

    // Centre the 48 dp target on the close icon; the inset keeps the target
    // inside this widget's bounds so it stays hit-testable.
    const iconCentreFromEdge = _trailingPadding + _removeIconSize / 2;
    const inset = _removeTarget / 2 - iconCentreFromEdge;
    // At least the 48 dp target tall, and taller when large text grows the
    // pill, so it is never clipped.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _removeTarget),
      child: Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: inset),
            child: chip,
          ),
          PositionedDirectional(
            end: 0,
            top: 0,
            bottom: 0,
            width: _removeTarget,
            child: Tooltip(
              message: removeTooltip,
              excludeFromSemantics: true,
              child: Semantics(
                button: true,
                enabled: !isRemoving,
                label: removeTooltip,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: isRemoving ? null : onRemove,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
