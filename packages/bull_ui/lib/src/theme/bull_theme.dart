import 'package:material_ui/material_ui.dart';

/// The `bull_ui` colour palette, injected by the app as a [ThemeExtension].
///
/// [BullTheme] is brightness-agnostic: it never hardcodes a colour. The app
/// builds one [BullTheme] from its light palette and another from its dark
/// palette, and registers each on the matching [ThemeData] via `extensions:`.
/// Components read colours through [BullThemeX.bull] (e.g.
/// `context.bull.primary`); derived fills use `tokenColor.withValues(alpha: …)`
/// so they adapt to both brightnesses automatically.
///
/// The fields are a 1:1 mirror of the app's `AppColors` palette — same names,
/// same meaning — so the app can wire every field through without translation.
/// This declares only the **shape**; no values live here (the keypad values `bull_ui` owns live in `BullKeypadColors`).
@immutable
class BullTheme extends ThemeExtension<BullTheme> {
  const BullTheme({
    required this.primary,
    required this.onPrimary,
    required this.primaryFixed,
    required this.onPrimaryFixed,
    required this.primaryText,
    required this.secondary,
    required this.onSecondary,
    required this.secondaryFixed,
    required this.secondaryFixedDim,
    required this.onSecondaryFixed,
    required this.tertiary,
    required this.onTertiary,
    required this.tertiaryContainer,
    required this.bitcoinOrange,
    required this.liquidTeal,
    required this.torPurple,
    required this.arkSlate,
    required this.arkBlue,
    required this.actionButton,
    required this.onActionButton,
    required this.banner,
    required this.onBanner,
    required this.bannerBorder,
    required this.cardBorder,
    required this.homeHeaderBackground,
    required this.background,
    required this.surface,
    required this.surfaceContainer,
    required this.surfaceContainerHighest,
    required this.surfaceBright,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.inverseSurface,
    required this.cardBackground,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.onSurfaceInkMuted,
    required this.border,
    required this.outline,
    required this.outlineVariant,
    required this.error,
    required this.onError,
    required this.errorContainer,
    required this.success,
    required this.onSuccess,
    required this.successContainer,
    required this.warning,
    required this.warningContainer,
    required this.info,
    required this.scrim,
    required this.overlay,
    required this.sheetBackground,
    required this.sheetEdge,
    required this.sheetScrim,
    required this.transparent,
    required this.surfaceFixed,
    required this.onSurfaceFixed,
    required this.shimmerBase,
    required this.shimmerHighlight,
  });

  // Primary colours.
  final Color primary;
  final Color onPrimary;
  final Color primaryFixed;
  final Color onPrimaryFixed;

  /// Accessible brand-red text/icon colour (lifted in dark OLED mode).
  final Color primaryText;

  // Secondary colours.
  final Color secondary;
  final Color onSecondary;
  final Color secondaryFixed;
  final Color secondaryFixedDim;
  final Color onSecondaryFixed;

  // Tertiary colours (accent).
  final Color tertiary;
  final Color onTertiary;
  final Color tertiaryContainer;

  /// Bitcoin asset colour (`#f7931a`).
  final Color bitcoinOrange;

  /// Liquid asset colour (`#2fa7a0`).
  final Color liquidTeal;

  /// Tor network accent colour.
  final Color torPurple;

  /// Ark pattern & account accent colour.
  final Color arkSlate;
  final Color arkBlue;

  /// Secondary foreground on a patterned wallet balance.
  Color get walletHeroMuted =>
      Color.lerp(onSurfaceInkMuted, onPrimary, .58) ?? onPrimary;

  // Action buttons: the main wallet actions (Receive / Send)
  final Color actionButton;
  final Color onActionButton;

  // Banner: a card that asks for attention (e.g. the backup reminder)
  final Color banner;
  final Color onBanner;
  final Color bannerBorder;

  // Outline of a card that sits on the page, such as the shortcuts bar
  final Color cardBorder;

  // Behind the home header, seen when the page is pulled down
  final Color homeHeaderBackground;

  // Surface colours.
  final Color background;
  final Color surface;
  final Color surfaceContainer;
  final Color surfaceContainerHighest;
  final Color surfaceBright;
  final Color onSurface;
  final Color onSurfaceVariant;
  final Color inverseSurface;
  final Color cardBackground;

  // Text colours.
  final Color text;
  final Color textSecondary;
  final Color textMuted;
  final Color onSurfaceInkMuted;

  // Border colours.
  final Color border;
  final Color outline;
  final Color outlineVariant;

  // Status colours.
  final Color error;
  final Color onError;
  final Color errorContainer;
  final Color success;
  final Color onSuccess;
  final Color successContainer;
  final Color warning;
  final Color warningContainer;
  final Color info;

  // Overlay colours.
  final Color scrim;
  final Color overlay;
  final Color sheetBackground;
  final Color sheetEdge;
  final Color sheetScrim;

  // Fixed colours (same in both themes).
  final Color transparent;
  final Color surfaceFixed;
  final Color onSurfaceFixed;

  // Shimmer / loading colours.
  final Color shimmerBase;
  final Color shimmerHighlight;

  @override
  BullTheme copyWith({
    Color? primary,
    Color? onPrimary,
    Color? primaryFixed,
    Color? onPrimaryFixed,
    Color? primaryText,
    Color? secondary,
    Color? onSecondary,
    Color? secondaryFixed,
    Color? secondaryFixedDim,
    Color? onSecondaryFixed,
    Color? tertiary,
    Color? onTertiary,
    Color? tertiaryContainer,
    Color? bitcoinOrange,
    Color? liquidTeal,
    Color? torPurple,
    Color? arkSlate,
    Color? arkBlue,
    Color? actionButton,
    Color? onActionButton,
    Color? banner,
    Color? onBanner,
    Color? bannerBorder,
    Color? cardBorder,
    Color? homeHeaderBackground,
    Color? background,
    Color? surface,
    Color? surfaceContainer,
    Color? surfaceContainerHighest,
    Color? surfaceBright,
    Color? onSurface,
    Color? onSurfaceVariant,
    Color? inverseSurface,
    Color? cardBackground,
    Color? text,
    Color? textSecondary,
    Color? textMuted,
    Color? onSurfaceInkMuted,
    Color? border,
    Color? outline,
    Color? outlineVariant,
    Color? error,
    Color? onError,
    Color? errorContainer,
    Color? success,
    Color? onSuccess,
    Color? successContainer,
    Color? warning,
    Color? warningContainer,
    Color? info,
    Color? scrim,
    Color? overlay,
    Color? sheetBackground,
    Color? sheetEdge,
    Color? sheetScrim,
    Color? transparent,
    Color? surfaceFixed,
    Color? onSurfaceFixed,
    Color? shimmerBase,
    Color? shimmerHighlight,
  }) {
    return BullTheme(
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primaryFixed: primaryFixed ?? this.primaryFixed,
      onPrimaryFixed: onPrimaryFixed ?? this.onPrimaryFixed,
      primaryText: primaryText ?? this.primaryText,
      secondary: secondary ?? this.secondary,
      onSecondary: onSecondary ?? this.onSecondary,
      secondaryFixed: secondaryFixed ?? this.secondaryFixed,
      secondaryFixedDim: secondaryFixedDim ?? this.secondaryFixedDim,
      onSecondaryFixed: onSecondaryFixed ?? this.onSecondaryFixed,
      tertiary: tertiary ?? this.tertiary,
      onTertiary: onTertiary ?? this.onTertiary,
      tertiaryContainer: tertiaryContainer ?? this.tertiaryContainer,
      bitcoinOrange: bitcoinOrange ?? this.bitcoinOrange,
      liquidTeal: liquidTeal ?? this.liquidTeal,
      torPurple: torPurple ?? this.torPurple,
      arkSlate: arkSlate ?? this.arkSlate,
      arkBlue: arkBlue ?? this.arkBlue,
      actionButton: actionButton ?? this.actionButton,
      onActionButton: onActionButton ?? this.onActionButton,
      banner: banner ?? this.banner,
      onBanner: onBanner ?? this.onBanner,
      bannerBorder: bannerBorder ?? this.bannerBorder,
      cardBorder: cardBorder ?? this.cardBorder,
      homeHeaderBackground: homeHeaderBackground ?? this.homeHeaderBackground,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceContainer: surfaceContainer ?? this.surfaceContainer,
      surfaceContainerHighest:
          surfaceContainerHighest ?? this.surfaceContainerHighest,
      surfaceBright: surfaceBright ?? this.surfaceBright,
      onSurface: onSurface ?? this.onSurface,
      onSurfaceVariant: onSurfaceVariant ?? this.onSurfaceVariant,
      inverseSurface: inverseSurface ?? this.inverseSurface,
      cardBackground: cardBackground ?? this.cardBackground,
      text: text ?? this.text,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      onSurfaceInkMuted: onSurfaceInkMuted ?? this.onSurfaceInkMuted,
      border: border ?? this.border,
      outline: outline ?? this.outline,
      outlineVariant: outlineVariant ?? this.outlineVariant,
      error: error ?? this.error,
      onError: onError ?? this.onError,
      errorContainer: errorContainer ?? this.errorContainer,
      success: success ?? this.success,
      onSuccess: onSuccess ?? this.onSuccess,
      successContainer: successContainer ?? this.successContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      info: info ?? this.info,
      scrim: scrim ?? this.scrim,
      overlay: overlay ?? this.overlay,
      sheetBackground: sheetBackground ?? this.sheetBackground,
      sheetEdge: sheetEdge ?? this.sheetEdge,
      sheetScrim: sheetScrim ?? this.sheetScrim,
      transparent: transparent ?? this.transparent,
      surfaceFixed: surfaceFixed ?? this.surfaceFixed,
      onSurfaceFixed: onSurfaceFixed ?? this.onSurfaceFixed,
      shimmerBase: shimmerBase ?? this.shimmerBase,
      shimmerHighlight: shimmerHighlight ?? this.shimmerHighlight,
    );
  }

  @override
  BullTheme lerp(covariant ThemeExtension<BullTheme>? other, double t) {
    if (other is! BullTheme) return this;
    return BullTheme(
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primaryFixed: Color.lerp(primaryFixed, other.primaryFixed, t)!,
      onPrimaryFixed: Color.lerp(onPrimaryFixed, other.onPrimaryFixed, t)!,
      primaryText: Color.lerp(primaryText, other.primaryText, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      onSecondary: Color.lerp(onSecondary, other.onSecondary, t)!,
      secondaryFixed: Color.lerp(secondaryFixed, other.secondaryFixed, t)!,
      secondaryFixedDim: Color.lerp(
        secondaryFixedDim,
        other.secondaryFixedDim,
        t,
      )!,
      onSecondaryFixed: Color.lerp(
        onSecondaryFixed,
        other.onSecondaryFixed,
        t,
      )!,
      tertiary: Color.lerp(tertiary, other.tertiary, t)!,
      onTertiary: Color.lerp(onTertiary, other.onTertiary, t)!,
      tertiaryContainer: Color.lerp(
        tertiaryContainer,
        other.tertiaryContainer,
        t,
      )!,
      bitcoinOrange: Color.lerp(bitcoinOrange, other.bitcoinOrange, t)!,
      liquidTeal: Color.lerp(liquidTeal, other.liquidTeal, t)!,
      torPurple: Color.lerp(torPurple, other.torPurple, t)!,
      arkSlate: Color.lerp(arkSlate, other.arkSlate, t)!,
      arkBlue: Color.lerp(arkBlue, other.arkBlue, t) ?? arkBlue,
      actionButton: Color.lerp(actionButton, other.actionButton, t)!,
      onActionButton: Color.lerp(onActionButton, other.onActionButton, t)!,
      banner: Color.lerp(banner, other.banner, t) ?? banner,
      onBanner: Color.lerp(onBanner, other.onBanner, t) ?? onBanner,
      bannerBorder:
          Color.lerp(bannerBorder, other.bannerBorder, t) ?? bannerBorder,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      homeHeaderBackground:
          Color.lerp(homeHeaderBackground, other.homeHeaderBackground, t) ??
          homeHeaderBackground,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceContainer: Color.lerp(
        surfaceContainer,
        other.surfaceContainer,
        t,
      )!,
      surfaceContainerHighest: Color.lerp(
        surfaceContainerHighest,
        other.surfaceContainerHighest,
        t,
      )!,
      surfaceBright: Color.lerp(surfaceBright, other.surfaceBright, t)!,
      onSurface: Color.lerp(onSurface, other.onSurface, t)!,
      onSurfaceVariant: Color.lerp(
        onSurfaceVariant,
        other.onSurfaceVariant,
        t,
      )!,
      inverseSurface: Color.lerp(inverseSurface, other.inverseSurface, t)!,
      cardBackground: Color.lerp(cardBackground, other.cardBackground, t)!,
      text: Color.lerp(text, other.text, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      onSurfaceInkMuted: Color.lerp(
        onSurfaceInkMuted,
        other.onSurfaceInkMuted,
        t,
      )!,
      border: Color.lerp(border, other.border, t)!,
      outline: Color.lerp(outline, other.outline, t)!,
      outlineVariant: Color.lerp(outlineVariant, other.outlineVariant, t)!,
      error: Color.lerp(error, other.error, t)!,
      onError: Color.lerp(onError, other.onError, t)!,
      errorContainer: Color.lerp(errorContainer, other.errorContainer, t)!,
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t) ?? onSuccess,
      successContainer: Color.lerp(
        successContainer,
        other.successContainer,
        t,
      )!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(
        warningContainer,
        other.warningContainer,
        t,
      )!,
      info: Color.lerp(info, other.info, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
      overlay: Color.lerp(overlay, other.overlay, t)!,
      sheetBackground:
          Color.lerp(sheetBackground, other.sheetBackground, t) ??
          sheetBackground,
      sheetEdge: Color.lerp(sheetEdge, other.sheetEdge, t) ?? sheetEdge,
      sheetScrim: Color.lerp(sheetScrim, other.sheetScrim, t) ?? sheetScrim,
      transparent: Color.lerp(transparent, other.transparent, t)!,
      surfaceFixed: Color.lerp(surfaceFixed, other.surfaceFixed, t)!,
      onSurfaceFixed: Color.lerp(onSurfaceFixed, other.onSurfaceFixed, t)!,
      shimmerBase: Color.lerp(shimmerBase, other.shimmerBase, t)!,
      shimmerHighlight: Color.lerp(
        shimmerHighlight,
        other.shimmerHighlight,
        t,
      )!,
    );
  }
}

/// Accessor for the injected [BullTheme] off any [BuildContext].
extension BullThemeX on BuildContext {
  /// The active [BullTheme]. Throws if the app did not register one — every
  /// `bull_ui` consumer must wrap its tree in a [Theme] carrying a [BullTheme]
  /// extension (the app does this in its `ThemeData`).
  BullTheme get bull => Theme.of(this).extension<BullTheme>()!;
}
