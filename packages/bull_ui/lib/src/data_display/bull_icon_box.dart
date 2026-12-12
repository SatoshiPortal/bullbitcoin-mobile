import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Fill of a [BullIconBox] (prototype `.ico`, `.ico.red`, `.ico.ink`,
/// `.ico.line`).
enum BullIconBoxTone {
  /// Paper-2 square with an ink glyph (default).
  neutral,

  /// Brand red square with a white glyph.
  red,

  /// Ink square with a paper glyph.
  ink,

  /// Transparent square ringed in ink.
  line,
}

/// Square icon tile leading rows and heading empty or error states.
class BullIconBox extends StatelessWidget {
  const BullIconBox({
    super.key,
    this.icon,
    this.child,
    this.size = 40,
    this.tone = BullIconBoxTone.neutral,
  }) : assert(
         (icon == null) != (child == null),
         'Pass exactly one of icon or child',
       );

  final IconData? icon;

  /// Custom glyph (for example an asset image) instead of [icon].
  final Widget? child;

  /// Side of the square; the glyph scales at 55 %.
  final double size;
  final BullIconBoxTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final (Color fill, Color glyph) = switch (tone) {
      BullIconBoxTone.neutral => (colors.surface, colors.text),
      BullIconBoxTone.red => (colors.primary, colors.onPrimaryFixed),
      BullIconBoxTone.ink => (colors.text, colors.background),
      BullIconBoxTone.line => (colors.transparent, colors.text),
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(context.bullShapes.button),
        border: tone == BullIconBoxTone.line
            ? Border.all(color: colors.text, width: 1.5)
            : null,
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: glyph, size: size * 0.55),
        child: child ?? Icon(icon),
      ),
    );
  }
}
