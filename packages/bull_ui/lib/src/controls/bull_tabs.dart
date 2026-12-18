import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Full-width underline tabs (prototype `.tabs`): uppercase labels on a
/// hairline, the selected one in ink over a 3 px brand-red bar.
///
/// The caller owns the selection; a tab reports its value through
/// [onSelected].
class BullTabs extends StatelessWidget {
  const BullTabs({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.labelBuilder,
    this.disabledItems = const {},
  }) : assert(items.length > 0, 'BullTabs requires at least one item');

  /// The ordered tab values, displayed as labels by default.
  final List<String> items;

  /// The selected value.
  final String selected;

  /// Fired with the tapped value when it is not already selected.
  final ValueChanged<String> onSelected;

  /// Resolves a display label without changing the identity of the tab.
  final String Function(String)? labelBuilder;

  /// Values that cannot be selected.
  final Set<String> disabledItems;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              child: _BullTab(
                label: labelBuilder?.call(item) ?? item,
                selected: item == selected,
                enabled: !disabledItems.contains(item),
                onTap: () {
                  if (item != selected) onSelected(item);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _BullTab extends StatelessWidget {
  const _BullTab({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final foreground = selected
        ? colors.text
        : colors.textMuted.withValues(alpha: enabled ? 1 : 0.5);
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? colors.primary : colors.transparent,
                width: 3,
              ),
            ),
          ),
          child: Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: context.bullType.sectionLabel.copyWith(color: foreground),
          ),
        ),
      ),
    );
  }
}
