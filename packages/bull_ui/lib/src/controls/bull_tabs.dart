import 'package:material_ui/material_ui.dart';

import '../theme/bull_icon.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_typography.dart';

/// One tab of a [BullTabs].
class BullTabItem {
  /// Creates a tab; the optional [icon] sits before the label.
  const BullTabItem({required this.label, this.icon});

  /// The tab name, shown uppercase by [BullTabs] and read as-is by semantics.
  final String label;

  /// An optional glyph leading the label; [BullTabs] draws it at 18 px.
  final IconData? icon;
}

/// Full-width underline tabs.
///
/// The tabs share the width equally and sit on a 1 px hairline; the selected
/// tab is ink with a 3 px primary underline over that hairline. The caller
/// owns the gutters: the control has no outer padding, as the prototype's
/// tab row sits inside the screen's body.
class BullTabs extends StatelessWidget {
  /// Creates the row from [items] and the index currently selected.
  ///
  /// The constructor stays const; the count-dependent bounds (at least one
  /// [items] entry, [selectedIndex] in range) are asserted in [build].
  const BullTabs({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  /// The tabs, in reading order.
  final List<BullTabItem> items;

  /// The index of the selected tab.
  final int selectedIndex;

  /// Fired with a tab's index when it is tapped, including the selected tab;
  /// the caller decides whether that is a no-op.
  final ValueChanged<int> onSelected;

  /// Height of a tab's optional icon, in logical px.
  static const double iconSize = 18;

  /// Gap between a tab's icon and its label, in logical px.
  static const double iconGap = 6;

  /// Height of the selected tab's underline, in logical px.
  static const double underlineHeight = 3;

  @override
  Widget build(BuildContext context) {
    // The constructor stays const, so the count-dependent bounds are asserted
    // at build time in debug, as BullActionDock does for its action count.
    assert(items.isNotEmpty, 'BullTabs requires at least one tab');
    assert(
      selectedIndex >= 0 && selectedIndex < items.length,
      'selectedIndex $selectedIndex is outside 0..${items.length - 1}',
    );
    return Semantics(
      container: true,
      child: Row(
        children: [
          for (var index = 0; index < items.length; index++)
            Expanded(
              child: _Tab(
                item: items[index],
                index: index,
                selected: index == selectedIndex,
                onSelected: onSelected,
              ),
            ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.item,
    required this.index,
    required this.selected,
    required this.onSelected,
  });

  final BullTabItem item;
  final int index;
  final bool selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final foreground = selected ? colors.text : colors.textMuted;
    final icon = item.icon;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      onTap: () => onSelected(index),
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => onSelected(index),
          child: Stack(
            children: [
              // The hairline is per tab so the selected underline can paint
              // over its own segment instead of sitting above it.
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: colors.border)),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 12, 0, 11),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      BullIcon(
                        icon,
                        size: BullTabs.iconSize,
                        color: foreground,
                      ),
                      const SizedBox(width: BullTabs.iconGap),
                    ],
                    Flexible(
                      child: Text(
                        item.label.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: context.bullType.caption.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: BullTypography.eyebrowLetterSpacing,
                          color: foreground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: BullTabs.underlineHeight,
                  child: ColoredBox(color: colors.primary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
