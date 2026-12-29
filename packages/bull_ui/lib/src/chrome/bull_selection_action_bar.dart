import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Sticky bottom bar with a summary line above a row of action buttons
/// (typically `BullButton.secondary` buttons). **New (key gap).** Generic
/// slots — the feature supplies the [summary] string and the [actions] widgets.
class BullSelectionActionBar extends StatelessWidget {
  const BullSelectionActionBar({
    super.key,
    this.summary,
    this.topActions = const [],
    required this.actions,
  });

  /// Summary line, e.g. "3 selected · total 0.001 BTC".
  final String? summary;

  /// Action buttons laid out in an even row.
  final List<Widget> actions;

  /// An optional row of action buttons above [actions], laid out the same way.
  final List<Widget> topActions;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Container(
      decoration: BoxDecoration(
        // The page's own background (pure black on dark), as every footer:
        // a hairline, no raised surface.
        color: colors.background,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (summary case final summary?) ...[
                Text(
                  summary,
                  style: context.bullType.body
                      .copyWith(fontWeight: FontWeight.w500)
                      .copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.text,
                      ),
                ),
                const SizedBox(height: 8),
              ],
              if (topActions.isNotEmpty) ...[
                _ActionRow(actions: topActions),
                const SizedBox(height: BullSpacing.xs),
              ],
              _ActionRow(actions: actions),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.actions});

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 0; i < actions.length; i++) ...[
        if (i > 0) const SizedBox(width: BullSpacing.xs),
        Expanded(child: actions[i]),
      ],
    ],
  );
}
