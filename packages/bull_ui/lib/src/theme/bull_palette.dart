import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// The app palette a [ThemeData] was built from, injected as a [ThemeExtension] next to `BullTheme`.
///
/// `BullTheme` carries the colours components draw with; [BullPalette] keeps the whole `AppColors` record, so `context.appColors` follows the theme that is actually active — Bull's default palette or an opt-in preset.
@immutable
class BullPalette extends ThemeExtension<BullPalette> {
  /// The palette the active theme was built from.
  final AppColors colors;

  const BullPalette(this.colors);

  /// The app's palette for [brightness]; a theme that registers no [BullPalette] falls back to it.
  static AppColors defaultFor(Brightness brightness) =>
      brightness == Brightness.dark ? AppColors.dark : AppColors.light;

  @override
  BullPalette copyWith({AppColors? colors}) =>
      BullPalette(colors ?? this.colors);

  /// Switches from this palette to [other] at `t < 0.5`.
  ///
  /// `AppColors` holds plain consts with no per-field interpolation, so a blended
  /// palette would invent colours neither theme declares; the midpoint step keeps
  /// every frame on a real palette instead.
  @override
  BullPalette lerp(covariant ThemeExtension<BullPalette>? other, double t) {
    if (other is! BullPalette) return this;
    return t < 0.5 ? this : other;
  }
}

/// Accessor for the active [BullPalette] off any [BuildContext].
extension BullPaletteX on BuildContext {
  /// The active [BullPalette], or the brightness's default palette when the theme registers none.
  BullPalette get bullPalette {
    final theme = Theme.of(this);
    return theme.extension<BullPalette>() ??
        BullPalette(BullPalette.defaultFor(theme.brightness));
  }
}
