import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:material_ui/material_ui.dart';

/// A removable active-filter chip (label + ✕). **New.** Used in the sub-header
/// to show which filters are applied; tapping the chip fires [onRemove], within
/// a 48 dp target named by the localized "Delete" tooltip.
class BullFilterChip extends StatelessWidget {
  const BullFilterChip({super.key, required this.label, required this.onRemove})
    : selected = null,
      onSelected = null,
      selectionColor = null;

  const BullFilterChip.selectable({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.selectionColor,
  }) : onRemove = null;

  /// The filter description.
  final String label;

  /// Fired when the user removes the filter.
  final VoidCallback? onRemove;
  final bool? selected;
  final ValueChanged<bool>? onSelected;
  final Color? selectionColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final child = Container(
      padding: const EdgeInsets.only(left: 8, right: 8, top: 4, bottom: 4),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(context.bullShapes.chip),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: context.bullType.label.copyWith(
              fontWeight: FontWeight.w500,
              color: colors.primaryText,
            ),
          ),
          if (onSelected == null) ...[
            const SizedBox(width: 4),
            BullIcon(BullIcons.close, size: 13, color: colors.primaryText),
          ],
        ],
      ),
    );
    final onSelect = onSelected;
    if (onSelect == null) {
      return Tooltip(
        message: MaterialLocalizations.of(context).deleteButtonTooltip,
        child: Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onRemove,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: kMinInteractiveDimension,
                minHeight: kMinInteractiveDimension,
              ),
              child: Center(widthFactor: 1, heightFactor: 1, child: child),
            ),
          ),
        ),
      );
    }
    final isSelected = selected ?? false;
    final fill = selectionColor ?? colors.primary;
    // Border and label read on the surface, so they use the text-safe red.
    final accent = selectionColor ?? colors.primaryText;
    final radius = BorderRadius.circular(context.bullShapes.dot);
    // The 48 dp box takes taps around the chip; the ripple stays on the chip.
    return Semantics(
      label: label,
      button: true,
      selected: isSelected,
      onTap: () => onSelect(!isSelected),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () => onSelect(!isSelected),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: kMinInteractiveDimension,
            minHeight: kMinInteractiveDimension,
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Material(
              color: (isSelected ? fill : colors.surface).withValues(
                alpha: isSelected ? 0.2 : 1,
              ),
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: radius,
                side: BorderSide(color: isSelected ? accent : colors.border),
              ),
              child: InkWell(
                excludeFromSemantics: true,
                onTap: () => onSelect(!isSelected),
                borderRadius: radius,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    label,
                    style: context.bullType.label.copyWith(
                      color: isSelected ? accent : colors.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
