import 'package:material_ui/material_ui.dart';

/// A sheet meets the bottom of the viewport, so only its top and sides are outlined.
class BullSheetBorder extends RoundedRectangleBorder {
  BullSheetBorder({required double radius, required Color edge})
    : super(
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
        side: edge.a == 0 ? BorderSide.none : BorderSide(color: edge),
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
