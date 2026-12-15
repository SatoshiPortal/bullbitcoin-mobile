import 'package:material_ui/material_ui.dart';

/// A sheet meets the bottom of the viewport, so only its top and sides are outlined.
class BullSheetBorder extends RoundedRectangleBorder {
  BullSheetBorder({required double radius, required Color edge})
    : super(
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
        side: edge.a == 0 ? BorderSide.none : BorderSide(color: edge),
      );

  const BullSheetBorder._({required super.borderRadius, required super.side});

  @override
  BullSheetBorder copyWith({
    BorderSide? side,
    BorderRadiusGeometry? borderRadius,
  }) => BullSheetBorder._(
    borderRadius: borderRadius ?? this.borderRadius,
    side: side ?? this.side,
  );

  @override
  ShapeBorder scale(double t) =>
      copyWith(side: side.scale(t), borderRadius: borderRadius * t);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) {
    if (a is RoundedRectangleBorder) return _lerp(a, this, t);
    return super.lerpFrom(a, t);
  }

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) {
    if (b is RoundedRectangleBorder) return _lerp(this, b, t);
    return super.lerpTo(b, t);
  }

  static BullSheetBorder _lerp(
    RoundedRectangleBorder a,
    RoundedRectangleBorder b,
    double t,
  ) => BullSheetBorder._(
    side: BorderSide.lerp(a.side, b.side, t),
    borderRadius:
        BorderRadiusGeometry.lerp(a.borderRadius, b.borderRadius, t) ??
        BorderRadius.zero,
  );

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.save();
    canvas.clipRect(rect);
    super.paint(
      canvas,
      Rect.fromLTRB(rect.left, rect.top, rect.right, rect.bottom + side.width),
      textDirection: textDirection,
    );
    canvas.restore();
  }
}
