import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Thin square-capped line glyphs of the Field Manual icon set (24 × 24 grid,
/// 1.8 stroke, square caps, miter joins), for the chrome where the prototype
/// draws them: back, disclosure chevrons and close.
enum BullGlyphShape {
  /// `M15 4 l-8 8 8 8`.
  back,

  /// `M9 5 l7 7 -7 7`.
  chevronRight,

  /// `M5 9 l7 7 7 -7`.
  chevronDown,

  /// `M6 6 l12 12 M18 6 L6 18`.
  close,

  /// `M4.5 12.5 l5 5 10-11`.
  check,

  /// `M12 5 v14 M5 12 h14`.
  plus,

  /// Circle r9 with a meridian, an equator and two longitudes.
  globe,
}

/// Paints a [BullGlyphShape] at [size] in [color] (defaults to the ambient
/// [IconTheme] colour), mirrored in right-to-left layouts for the
/// directional shapes.
class BullGlyph extends StatelessWidget {
  const BullGlyph(this.shape, {super.key, this.size = 22, this.color});

  final BullGlyphShape shape;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final mirrored =
        rtl &&
        (shape == BullGlyphShape.back || shape == BullGlyphShape.chevronRight);
    final paint = CustomPaint(
      size: Size.square(size),
      painter: _GlyphPainter(
        shape,
        color ?? IconTheme.of(context).color ?? context.bull.text,
      ),
    );
    return ExcludeSemantics(
      child: mirrored ? Transform.flip(flipX: true, child: paint) : paint,
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.shape, this.color);

  final BullGlyphShape shape;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * k
      ..strokeCap = StrokeCap.square
      ..strokeJoin = StrokeJoin.miter;
    final path = Path();
    void line(List<double> xy) {
      path.moveTo(xy[0] * k, xy[1] * k);
      for (var i = 2; i < xy.length; i += 2) {
        path.lineTo(xy[i] * k, xy[i + 1] * k);
      }
    }

    switch (shape) {
      case BullGlyphShape.back:
        line([15, 4, 7, 12, 15, 20]);
      case BullGlyphShape.chevronRight:
        line([9, 5, 16, 12, 9, 19]);
      case BullGlyphShape.chevronDown:
        line([5, 9, 12, 16, 19, 9]);
      case BullGlyphShape.close:
        line([6, 6, 18, 18]);
        line([18, 6, 6, 18]);
      case BullGlyphShape.check:
        line([4.5, 12.5, 9.5, 17.5, 19.5, 6.5]);
      case BullGlyphShape.plus:
        line([12, 5, 12, 19]);
        line([5, 12, 19, 12]);
      case BullGlyphShape.globe:
        path.addOval(
          Rect.fromCircle(center: Offset(12 * k, 12 * k), radius: 9 * k),
        );
        line([3, 12, 21, 12]);
        path
          ..moveTo(12 * k, 3 * k)
          ..cubicTo(15.5 * k, 6.5 * k, 15.5 * k, 17.5 * k, 12 * k, 21 * k)
          ..moveTo(12 * k, 3 * k)
          ..cubicTo(8.5 * k, 6.5 * k, 8.5 * k, 17.5 * k, 12 * k, 21 * k);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.shape != shape || old.color != color;
}
