import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// How a balance header paints its background image, injected by the app as a [ThemeExtension] next to `BullShapes`.
///
/// [standard] holds Bull's treatment: the middle of the image, darkened, under a fade from the top. An app whose header image is already drawn for the header can show it whole and untouched.
@immutable
class BullHeaderStyle extends ThemeExtension<BullHeaderStyle> {
  /// The share of the image's width the header shows, centred: 1 shows it whole, less crops its sides.
  final double imageWidthFactor;

  /// Opacity of the header colour laid over the image: 0 leaves the image untouched.
  final double dim;

  /// Whether the header colour fades in from the top, over the image.
  final bool fadeFromTop;

  const BullHeaderStyle({
    required this.imageWidthFactor,
    required this.dim,
    required this.fadeFromTop,
  });

  /// Bull's header: the middle 80% of the image, darkened by 30%, under a fade from the top.
  static const standard = BullHeaderStyle(
    imageWidthFactor: 0.8,
    dim: 0.3,
    fadeFromTop: true,
  );

  @override
  BullHeaderStyle copyWith({
    double? imageWidthFactor,
    double? dim,
    bool? fadeFromTop,
  }) {
    return BullHeaderStyle(
      imageWidthFactor: imageWidthFactor ?? this.imageWidthFactor,
      dim: dim ?? this.dim,
      fadeFromTop: fadeFromTop ?? this.fadeFromTop,
    );
  }

  @override
  BullHeaderStyle lerp(
    covariant ThemeExtension<BullHeaderStyle>? other,
    double t,
  ) {
    if (other is! BullHeaderStyle) return this;
    return BullHeaderStyle(
      imageWidthFactor:
          lerpDouble(imageWidthFactor, other.imageWidthFactor, t) ??
          imageWidthFactor,
      dim: lerpDouble(dim, other.dim, t) ?? dim,
      fadeFromTop: t < 0.5 ? fadeFromTop : other.fadeFromTop,
    );
  }
}

/// Accessor for the injected [BullHeaderStyle] off any [BuildContext].
extension BullHeaderStyleX on BuildContext {
  /// The active [BullHeaderStyle], or [BullHeaderStyle.standard] when the theme registers none.
  BullHeaderStyle get bullHeaderStyle =>
      Theme.of(this).extension<BullHeaderStyle>() ?? BullHeaderStyle.standard;
}
