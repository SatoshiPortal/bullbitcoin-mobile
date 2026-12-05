import 'package:material_ui/material_ui.dart';

import 'bull_typography.dart';

/// How a `BullButton` sizes itself and sets its label, injected by the app as a
/// [ThemeExtension] next to `BullShapes`.
///
/// [standard] holds Bull's live treatment: a 52 px height, the subtitle role at
/// weight 700, and the label exactly as the caller passes it. A preset switches
/// the same widget to a different height, role, case and tracking without a
/// boolean branch in the widget.
@immutable
class BullButtonStyle extends ThemeExtension<BullButtonStyle> {
  /// Height of a full-size role button, in logical px.
  final double height;

  /// Height of a compact role button, in logical px.
  final double compactHeight;

  /// The type-scale role the default label is set in.
  final BullTextRole labelRole;

  /// Whether the visible label is uppercased; the tooltip keeps the caller's text.
  final bool uppercase;

  /// Letter spacing of the label, or null to keep the role's own.
  final double? labelTracking;

  const BullButtonStyle({
    required this.height,
    required this.compactHeight,
    required this.labelRole,
    required this.uppercase,
    required this.labelTracking,
  });

  /// Bull's live button: 52 px, the 18 px subtitle role, no added tracking and
  /// the caller's label case.
  static const standard = BullButtonStyle(
    height: 52,
    compactHeight: 48,
    labelRole: BullTextRole.subtitle,
    uppercase: false,
    labelTracking: null,
  );

  /// The "Field Manual" preset button: 54 px, the 14 px label role, uppercase,
  /// tracked as the prototype sets a call to action.
  static const fieldManual = BullButtonStyle(
    height: 54,
    compactHeight: 48,
    labelRole: BullTextRole.label,
    uppercase: true,
    labelTracking: BullTypography.ctaLetterSpacing,
  );

  @override
  BullButtonStyle copyWith({
    double? height,
    double? compactHeight,
    BullTextRole? labelRole,
    bool? uppercase,
    double? labelTracking,
  }) {
    return BullButtonStyle(
      height: height ?? this.height,
      compactHeight: compactHeight ?? this.compactHeight,
      labelRole: labelRole ?? this.labelRole,
      uppercase: uppercase ?? this.uppercase,
      labelTracking: labelTracking ?? this.labelTracking,
    );
  }

  /// Switches from this style to [other] at `t < 0.5`.
  ///
  /// Height, role, case and tracking are discrete choices, not quantities a
  /// blend between two themes could land between; the midpoint step keeps every
  /// frame on one declared style.
  @override
  BullButtonStyle lerp(
    covariant ThemeExtension<BullButtonStyle>? other,
    double t,
  ) {
    if (other is! BullButtonStyle) return this;
    return t < 0.5 ? this : other;
  }
}

/// Accessor for the injected [BullButtonStyle] off any [BuildContext].
extension BullButtonStyleX on BuildContext {
  /// The active [BullButtonStyle], or [BullButtonStyle.standard] when the theme
  /// registers none.
  BullButtonStyle get bullButtonStyle =>
      Theme.of(this).extension<BullButtonStyle>() ?? BullButtonStyle.standard;
}
