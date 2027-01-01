import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/data_display/bull_text.dart';
import 'package:bull_ui/src/feedback/bull_shimmer.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/src/layout/gap.dart';

/// One row of a [BullSelectableList].
class BullSelectableListItem {
  const BullSelectableListItem({
    this.iconPath,
    required this.title,
    required this.subtitle1,
    required this.subtitle2,
    this.subtitle2Widget,
    required this.value,
    this.isSubtitle2Loading = false,
  });

  /// Optional leading asset path (resolved by the host app's asset bundle).
  final String? iconPath;

  /// Primary line.
  final String title;

  /// First subtitle line.
  final String subtitle1;

  /// Second subtitle line.
  final String subtitle2;
  final Widget? subtitle2Widget;

  /// The value returned via `Navigator.pop` when this row is tapped.
  final String value;

  /// Renders a shimmering placeholder in place of [subtitle2] while the value
  /// it displays is still being fetched.
  final bool isSubtitle2Loading;
}

/// A vertical list of single-select cards.
///
/// Tapping a row reports its value to [onSelected] if supplied, or pops the
/// enclosing route with that value; the row matching [selectedValue] is shown
/// elevated and with a filled radio glyph.
class BullSelectableList extends StatelessWidget {
  const BullSelectableList({
    super.key,
    required this.items,
    required this.selectedValue,
    this.onSelected,
  });

  /// The rows to render.
  final List<BullSelectableListItem> items;

  /// The currently selected row's value.
  final String selectedValue;

  final ValueChanged<String>? onSelected;

  @override
  Widget build(BuildContext context) {
    final select = onSelected ?? (value) => Navigator.pop(context, value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in items) ...[
          _BullSelectableRow(
            key: ValueKey(item.title),
            item: item,
            onSelected: () => select(item.value),
            isSelected: item.value == selectedValue,
          ),
          const Gap(16),
        ],
      ],
    );
  }
}

class _BullSelectableRow extends StatelessWidget {
  const _BullSelectableRow({
    super.key,
    required this.item,
    required this.onSelected,
    required this.isSelected,
  });

  final BullSelectableListItem item;
  final Function() onSelected;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return MergeSemantics(
      child: Semantics(
        selected: isSelected,
        button: true,
        child: InkWell(
          radius: 2,
          onTap: onSelected,
          // A flat tile, outlined, its selection a heavier ink outline (Field
          // Manual): no shadow.
          child: Container(
            clipBehavior: Clip.hardEdge,
            decoration: BoxDecoration(
              color: colors.cardBackground,
              borderRadius: BorderRadius.circular(context.bullShapes.card),
              border: Border.all(
                color: isSelected ? colors.text : colors.border,
                width: isSelected ? 2 : 1,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.iconPath case final iconPath?)
                    Image.asset(iconPath, width: 24, height: 24),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        BullText(
                          item.title,
                          style: context.bullType.subtitle.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Gap(4),
                        BullText(
                          item.subtitle1,
                          style: context.bullType.caption,
                        ),
                        const Gap(2),
                        if (item.isSubtitle2Loading)
                          const BullShimmerLine(
                            width: 160,
                            height: 12,
                            padding: EdgeInsets.zero,
                          )
                        else if (item.subtitle2Widget case final widget?)
                          DefaultTextStyle.merge(
                            style: context.bullType.caption,
                            child: widget,
                          )
                        else
                          BullText(
                            item.subtitle2,
                            style: context.bullType.caption,
                          ),
                      ],
                    ),
                  ),
                  const Gap(8),
                  Icon(
                    isSelected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: isSelected ? colors.primary : colors.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
