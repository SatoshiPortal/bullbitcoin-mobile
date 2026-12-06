import 'package:material_ui/material_ui.dart';

import '../theme/bull_theme.dart';

/// A determinate progress bar, the companion of [BullFadingLinearProgress].
///
/// [BullFadingLinearProgress] is the indeterminate trigger bar; this one shows
/// a known ratio. Callers resolve the ratio themselves — an in-flight swap, a
/// user-visible count — and pass it as [value] in the 0..1 range, clamped.
///
/// The 4 px thickness and the square, flush-left fill come from the
/// prototype's `.bar-prog`: no radius, no shadow, no animation. The component
/// fills the width its parent gives it, so give it a bounded width.
class BullProgressBar extends StatelessWidget {
  /// Creates a determinate progress bar.
  const BullProgressBar({
    super.key,
    required this.value,
    this.color,
    this.trackColor,
    this.height = 4,
    this.semanticLabel,
  });

  /// Progress in the 0..1 range; clamped.
  final double value;

  /// The fill colour; the theme's primary colour when null.
  final Color? color;

  /// The track colour; the theme's border colour when null.
  final Color? trackColor;

  /// Bar thickness, in logical px; 4 as in the prototype.
  final double height;

  /// An optional label for the progress node; the value is always announced.
  final String? semanticLabel;

  double get _ratio => value.clamp(0.0, 1.0).toDouble();

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final ratio = _ratio;
    return Semantics(
      container: true,
      label: semanticLabel,
      value: '${(ratio * 100).round()}%',
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: trackColor ?? colors.border),
              Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: ratio,
                  heightFactor: 1,
                  child: ColoredBox(color: color ?? colors.primary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
