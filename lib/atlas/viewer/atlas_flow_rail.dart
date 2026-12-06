import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'atlas_format.dart';

/// The fifteen product flows, in manifest order, with their entry counts.
class AtlasFlowRail extends StatelessWidget {
  const AtlasFlowRail({
    required this.counts,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final Map<String, int> counts;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    return ColoredBox(
      color: colors.surfaceContainer,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text(
              'FLOWS',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.textMuted,
                letterSpacing: 1.2,
              ),
            ),
          ),
          for (final MapEntry(key: flow, value: count) in counts.entries)
            _FlowTile(
              label: atlasFlowLabel(flow),
              count: count,
              selected: flow == selected,
              onTap: () => onSelect(flow),
            ),
        ],
      ),
    );
  }
}

class _FlowTile extends StatelessWidget {
  const _FlowTile({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: selected ? colors.primary : colors.transparent,
              width: 3,
            ),
          ),
          color: selected ? colors.surfaceContainerHighest : colors.transparent,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: selected ? colors.primary : colors.text,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            Text(
              '$count',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
