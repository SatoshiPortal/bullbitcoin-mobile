import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:material_ui/material_ui.dart';

/// Answers intrinsic height queries with [height] without asking [child];
/// layout and paint are the child's own. Wrap a child that cannot answer
/// them, such as a `LayoutBuilder`, so it can sit inside `IntrinsicHeight`
/// (`BullScrollableColumn`). Internal to bull_ui.
class KnownIntrinsicHeight extends SingleChildRenderObjectWidget {
  const KnownIntrinsicHeight({required this.height, super.child});

  final double height;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderKnownIntrinsicHeight(height);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderKnownIntrinsicHeight renderObject,
  ) => renderObject.height = height;
}

class RenderKnownIntrinsicHeight extends RenderProxyBox {
  RenderKnownIntrinsicHeight(this._height);

  double _height;
  set height(double value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicHeight(double width) => _height;

  @override
  double computeMaxIntrinsicHeight(double width) => _height;
}
