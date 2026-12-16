import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'atlas_format.dart';

/// The product flows in manifest order, with their entry counts.
class AtlasFlowRail extends StatelessWidget {
  const AtlasFlowRail({
    required this.counts,
    required this.selected,
    required this.onSelect,
    this.focusNode,
    super.key,
  });

  final Map<String, int> counts;
  final String selected;
  final ValueChanged<String> onSelect;

  /// Focuses the selector as a whole, for a caller that returns focus to it.
  ///
  /// The pinned [PopupMenuButton] takes no focus node of its own, so the rail
  /// hosts this node above the button. It is skipped by traversal: keyboard
  /// users still land on the button itself, which opens the menu.
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Semantics(
      label: 'Select flow',
      child: Focus(
        focusNode: focusNode,
        skipTraversal: true,
        child: PopupMenuButton<String>(
          tooltip: 'Select flow',
          initialValue: selected,
          position: PopupMenuPosition.under,
          constraints: const BoxConstraints(minWidth: 284),
          onSelected: onSelect,
          itemBuilder: (context) => [
            for (final MapEntry(key: flow, value: count) in counts.entries)
              PopupMenuItem(
                value: flow,
                child: Semantics(
                  selected: flow == selected,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          atlasFlowLabel(flow),
                          style: context.bullType.body.copyWith(
                            color: flow == selected
                                ? colors.primaryText
                                : colors.text,
                          ),
                        ),
                      ),
                      Text(
                        '$count',
                        style: context.bullType.caption.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: colors.surfaceContainer,
              borderRadius: BorderRadius.circular(context.bullShapes.input),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${atlasFlowLabel(selected)} · ${counts[selected] ?? 0}',
                    style: context.bullType.body.copyWith(
                      color: colors.primaryText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(Icons.expand_more, color: colors.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
