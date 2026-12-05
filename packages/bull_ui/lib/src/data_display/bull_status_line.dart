import 'package:material_ui/material_ui.dart';

import '../theme/bull_pattern_colors.dart';
import '../theme/bull_surface_tone.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_typography.dart';

/// The tone of a [BullStatusLine] dot.
enum BullStatusTone {
  /// Nothing to report: the muted ink.
  neutral,

  /// Something needs attention: the warning colour.
  warning,

  /// The last action succeeded: the success colour.
  success,

  /// The last action failed: the error colour.
  error,
}

/// A compact one-line status under a hero or a section title.
///
/// A tone dot, the message and an optional muted detail replace the coloured
/// banners of the older screens; an optional trailing action keeps its own
/// semantics. On an ink surface the line reads the fixed [BullPatternInk]
/// foregrounds, including their signal colours: the theme's signals are tuned
/// for paper and are too dark on the darkened tile.
class BullStatusLine extends StatelessWidget {
  /// Creates a status line.
  const BullStatusLine({
    super.key,
    required this.message,
    this.tone = BullStatusTone.neutral,
    this.surface = BullSurfaceTone.paper,
    this.detail,
    this.action,
  });

  /// Diameter of the tone dot, in logical px.
  static const double dotSize = 7;

  /// The status text.
  final String message;

  /// The tone of the dot; it never colours the text.
  final BullStatusTone tone;

  /// The surface the line is drawn on; it changes only the resolved colours.
  final BullSurfaceTone surface;

  /// An optional muted continuation of [message].
  final String? detail;

  /// An optional trailing action that owns its own label.
  final Widget? action;

  bool get _onInk => surface == BullSurfaceTone.ink;

  Color _dotColor(BullTheme colors) => switch (tone) {
    BullStatusTone.neutral => _onInk ? BullPatternInk.muted : colors.textMuted,
    BullStatusTone.warning => _onInk ? BullPatternInk.warning : colors.warning,
    BullStatusTone.success => _onInk ? BullPatternInk.success : colors.success,
    BullStatusTone.error => _onInk ? BullPatternInk.error : colors.error,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final messageColor = _onInk ? BullPatternInk.text : colors.text;
    final detailColor = _onInk ? BullPatternInk.muted : colors.textMuted;
    final detail = this.detail;
    final action = this.action;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxActionWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth * 0.5
            : null;
        return Semantics(
          container: true,
          liveRegion: true,
          label: detail == null ? message : '$message $detail',
          child: Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: dotSize,
                  height: dotSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _dotColor(colors),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ExcludeSemantics(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: message,
                          style: type.label.copyWith(color: messageColor),
                        ),
                        if (detail != null)
                          TextSpan(
                            text: ' $detail',
                            style: type.caption.copyWith(color: detailColor),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (action != null) ...[
                const SizedBox(width: 8),
                if (maxActionWidth == null)
                  action
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxActionWidth),
                    child: action,
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}
