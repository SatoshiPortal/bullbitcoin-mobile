import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Label / value / sub triplet for the summary bar (the design's `Stat`).
/// **New.** Optional [accent] recolours the value (e.g. info-blue when any coin
/// is frozen).
class BullStatTile extends StatelessWidget {
  const BullStatTile({
    super.key,
    required this.label,
    this.value,
    this.valueWidget,
    this.sub,
    this.accent,
  }) : assert((value == null) != (valueWidget == null));

  /// Uppercase caption above the value.
  final String label;

  /// The primary value.
  final String? value;
  final Widget? valueWidget;

  /// Optional sub-line below the value.
  final String? sub;

  /// Optional colour override for the value.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: context.bullType.caption.copyWith(
            letterSpacing: 0.3,
            color: colors.textMuted,
          ),
        ),
        const SizedBox(height: 2),
        DefaultTextStyle.merge(
          style: context.bullType.body.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: accent ?? colors.text,
          ),
          child: valueWidget ?? Text(value ?? ''),
        ),
        if (sub != null) ...[
          const SizedBox(height: 2),
          Text(
            sub!,
            style: context.bullType.caption.copyWith(color: colors.textMuted),
          ),
        ],
      ],
    );
  }
}
