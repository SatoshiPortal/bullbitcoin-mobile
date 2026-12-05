import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'bull_theme.dart';
import 'bull_tokens.dart';
import 'bull_typography.dart';

/// How a `BullSegmented` paints its track, thumb and labels, injected by the app
/// as a [ThemeExtension] next to `BullShapes`.
///
/// [standard] reproduces Bull's live control from the active [BullTheme]; a
/// preset supplies its own geometry, type and colours for the same widget.
@immutable
class BullSegmentedStyle extends ThemeExtension<BullSegmentedStyle> {
  /// Height of the whole control, in logical px.
  final double height;

  /// Padding between the track's edge and the segments.
  final double innerPadding;

  /// The type-scale role every segment label is set in.
  final BullTextRole labelRole;

  /// Whether the segment labels are uppercased.
  final bool uppercase;

  /// Letter spacing of the labels, or null to keep the role's own.
  final double? labelTracking;

  /// Weight of the selected label.
  final FontWeight selectedWeight;

  /// Weight of the unselected and disabled labels.
  final FontWeight foregroundWeight;

  /// Fill of the track behind the segments.
  final Color track;

  /// Hairline around the track, or null for none.
  final Color? trackBorder;

  /// Fill of the selected segment's thumb.
  final Color thumb;

  /// Colour of the selected label.
  final Color selectedForeground;

  /// Colour of an unselected label.
  final Color foreground;

  /// Colour of a disabled label.
  final Color disabledForeground;

  const BullSegmentedStyle({
    required this.height,
    required this.innerPadding,
    required this.labelRole,
    required this.uppercase,
    required this.labelTracking,
    required this.selectedWeight,
    required this.foregroundWeight,
    required this.track,
    required this.trackBorder,
    required this.thumb,
    required this.selectedForeground,
    required this.foreground,
    required this.disabledForeground,
  });

  /// Bull's live segmented control: a 40 px track with 4 px of inset padding,
  /// the 14 px label role in original case, a page-coloured thumb on a track one
  /// step away from the page in both brightnesses.
  static BullSegmentedStyle standard(BullTheme colors, {required bool dark}) =>
      BullSegmentedStyle(
        height: BullSpacing.xl + BullSpacing.xs,
        innerPadding: BullSpacing.xxs,
        labelRole: BullTextRole.label,
        uppercase: false,
        labelTracking: null,
        selectedWeight: FontWeight.w500,
        foregroundWeight: FontWeight.w400,
        track: dark
            ? colors.surfaceContainer
            : colors.textMuted.withValues(alpha: 0.1),
        trackBorder: null,
        thumb: colors.background,
        selectedForeground: colors.primary,
        foreground: colors.secondary,
        disabledForeground: colors.outline.withValues(alpha: 0.5),
      );

  /// The "Field Manual" preset segmented control: a 44 px transparent track with
  /// a hairline outline and 3 px of inset padding, the 12 px caption role in
  /// uppercase at weight 700; the selected segment takes the ink fill and paper
  /// text, the rest muted text.
  static BullSegmentedStyle fieldManual(AppColors colors) => BullSegmentedStyle(
    height: 44,
    innerPadding: 3,
    labelRole: BullTextRole.caption,
    uppercase: true,
    labelTracking: 1,
    selectedWeight: FontWeight.w700,
    foregroundWeight: FontWeight.w700,
    track: colors.transparent,
    trackBorder: colors.border,
    thumb: colors.text,
    selectedForeground: colors.background,
    foreground: colors.textMuted,
    disabledForeground: colors.outline.withValues(alpha: 0.5),
  );

  @override
  BullSegmentedStyle copyWith({
    double? height,
    double? innerPadding,
    BullTextRole? labelRole,
    bool? uppercase,
    double? labelTracking,
    FontWeight? selectedWeight,
    FontWeight? foregroundWeight,
    Color? track,
    Color? trackBorder,
    Color? thumb,
    Color? selectedForeground,
    Color? foreground,
    Color? disabledForeground,
  }) {
    return BullSegmentedStyle(
      height: height ?? this.height,
      innerPadding: innerPadding ?? this.innerPadding,
      labelRole: labelRole ?? this.labelRole,
      uppercase: uppercase ?? this.uppercase,
      labelTracking: labelTracking ?? this.labelTracking,
      selectedWeight: selectedWeight ?? this.selectedWeight,
      foregroundWeight: foregroundWeight ?? this.foregroundWeight,
      track: track ?? this.track,
      trackBorder: trackBorder ?? this.trackBorder,
      thumb: thumb ?? this.thumb,
      selectedForeground: selectedForeground ?? this.selectedForeground,
      foreground: foreground ?? this.foreground,
      disabledForeground: disabledForeground ?? this.disabledForeground,
    );
  }

  /// Switches from this style to [other] at `t < 0.5`.
  ///
  /// Geometry, type and colours are declared per style, not interpolated: a
  /// blend between two themes could land between a paper track and an outlined
  /// one, so the midpoint step keeps every frame on one declared style.
  @override
  BullSegmentedStyle lerp(
    covariant ThemeExtension<BullSegmentedStyle>? other,
    double t,
  ) {
    if (other is! BullSegmentedStyle) return this;
    return t < 0.5 ? this : other;
  }
}

/// Accessor for the injected [BullSegmentedStyle] off any [BuildContext].
extension BullSegmentedStyleX on BuildContext {
  /// The active [BullSegmentedStyle], or [BullSegmentedStyle.standard] for the
  /// theme's brightness when the theme registers none.
  BullSegmentedStyle get bullSegmentedStyle {
    final theme = Theme.of(this);
    return theme.extension<BullSegmentedStyle>() ??
        BullSegmentedStyle.standard(
          bull,
          dark: theme.brightness == Brightness.dark,
        );
  }
}
