import 'package:material_ui/material_ui.dart';

class AppColors {
  // Primary colors
  final Color primary;
  final Color onPrimary;
  final Color primaryFixed;
  final Color onPrimaryFixed;

  // Secondary colors
  final Color secondary;
  final Color onSecondary;
  final Color secondaryFixed;
  final Color secondaryFixedDim;
  final Color onSecondaryFixed;

  // Tertiary colors (accent)
  final Color tertiary;
  final Color onTertiary;
  final Color tertiaryContainer;

  // Asset colors (same in both themes)
  final Color bitcoinOrange;

  // Action buttons: the main wallet actions (Receive / Send)
  final Color actionButton;
  final Color onActionButton;

  // Banner: a card that asks for attention (e.g. the backup reminder)
  final Color banner;
  final Color onBanner;
  final Color bannerBorder;

  // Outline of a card that sits on the page (wallet cards, quick actions)
  final Color cardBorder;

  // Behind the home header, seen when the page is pulled down
  final Color homeHeaderBackground;

  // The wallet cards on the home page
  final Color walletCardBackground;

  // Surface colors
  final Color background;
  final Color surface;
  final Color surfaceContainer;
  final Color surfaceContainerHighest;
  final Color surfaceBright;
  final Color onSurface;
  final Color onSurfaceVariant;
  final Color inverseSurface;
  final Color cardBackground;

  // Text colors
  final Color text;
  final Color textMuted;

  // Border colors
  final Color border;
  final Color outline;
  final Color outlineVariant;

  // Status colors
  final Color error;
  final Color onError;
  final Color errorContainer;
  final Color success;
  final Color onSuccess;
  final Color warning;
  final Color warningContainer;
  final Color info;

  // Overlay colors
  final Color scrim;
  final Color overlay;

  // Fixed colors (same in both themes)
  final Color transparent;
  final Color surfaceFixed;
  final Color onSurfaceFixed;

  // Shimmer/loading colors
  final Color shimmerBase;
  final Color shimmerHighlight;

  const AppColors({
    required this.primary,
    required this.onPrimary,
    required this.primaryFixed,
    required this.onPrimaryFixed,
    required this.secondary,
    required this.onSecondary,
    required this.secondaryFixed,
    required this.secondaryFixedDim,
    required this.onSecondaryFixed,
    required this.tertiary,
    required this.onTertiary,
    required this.tertiaryContainer,
    required this.bitcoinOrange,
    required this.actionButton,
    required this.onActionButton,
    required this.banner,
    required this.onBanner,
    required this.bannerBorder,
    required this.cardBorder,
    required this.homeHeaderBackground,
    required this.walletCardBackground,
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
    required this.textMuted,
    required this.border,
    required this.outline,
    required this.outlineVariant,
    required this.error,
    required this.onError,
    required this.errorContainer,
    required this.success,
    required this.onSuccess,
    required this.warning,
    required this.warningContainer,
    required this.info,
    required this.scrim,
    required this.overlay,
    required this.transparent,
    required this.surfaceFixed,
    required this.onSurfaceFixed,
    required this.shimmerBase,
    required this.shimmerHighlight,
  });

  static const light = AppColors(
    primary: Color(0xFFC50909),
    onPrimary: Color(0xFFFFFFFF),
    primaryFixed: Color(0xFFC50909),
    onPrimaryFixed: Color(0xFFFFFFFF),
    secondary: Color(0xFF000000),
    onSecondary: Color(0xFFFFFFFF),
    secondaryFixed: Color(0xFF000000),
    secondaryFixedDim: Color(0xFFC9CACD),
    onSecondaryFixed: Color(0xFFFFFFFF),
    tertiary: Color(0xFFFFCC00),
    onTertiary: Color(0xFFFF9500),
    tertiaryContainer: Color(0xFFFFF4E6),
    bitcoinOrange: Color(0xFFF7931A),
    actionButton: Color(0xFF000000),
    onActionButton: Color(0xFFFFFFFF),
    banner: Color(0xFF000000),
    onBanner: Color(0xFFF5F5F5),
    bannerBorder: Color(0x00000000),
    cardBorder: Color(0x00000000),
    homeHeaderBackground: Color(0xFF000000),
    walletCardBackground: Color(0xFFF5F5F5),
    background: Color(0xFFFFFFFF),
    surface: Color(0xFFF5F5F5),
    surfaceContainer: Color(0xFFE8E8E8),
    surfaceContainerHighest: Color(0xFFDCDCDC),
    surfaceBright: Color(0xFFFFFFFF),
    onSurface: Color(0xFF000000),
    onSurfaceVariant: Color(0xFF70747D),
    inverseSurface: Color(0xFF000000),
    cardBackground: Color(0xFFF5F5F5),
    text: Color(0xFF000000),
    textMuted: Color(0xFF70747D),
    border: Color(0xFFC9CACD),
    outline: Color(0xFFC9CACD),
    outlineVariant: Color(0xFFE8E8E8),
    error: Color(0xFFFF3B30),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFEBEE),
    success: Color(0xFF34C759),
    onSuccess: Color(0xFFFFFFFF),
    warning: Color(0xFFFB9300),
    warningContainer: Color(0xFFFFF4E6),
    info: Color(0xFF0063F7),
    scrim: Color(0x26000000),
    overlay: Color(0x80000000),
    transparent: Color(0x00000000),
    surfaceFixed: Color(0xFFF5F5F5),
    onSurfaceFixed: Color(0xFF000000),
    shimmerBase: Color(0xFFE0E0E0),
    shimmerHighlight: Color(0xFFF5F5F5),
  );

  static const dark = AppColors(
    primary: Color(0xFFC50909),
    onPrimary: Color(0xFFFFFFFF),
    primaryFixed: Color(0xFFC50909),
    onPrimaryFixed: Color(0xFFFFFFFF),
    secondary: Color(0xFFFFFFFF),
    onSecondary: Color(0xFF15171C),
    secondaryFixed: Color(0xFF15171C),
    secondaryFixedDim: Color(0xFF58585A),
    onSecondaryFixed: Color(0xFFFFFFFF),
    tertiary: Color(0xFFFFCC00),
    onTertiary: Color(0xFFFF9F0A),
    tertiaryContainer: Color(0xFF3D2D00),
    bitcoinOrange: Color(0xFFF7931A),
    actionButton: Color(0xFFFFFFFF),
    onActionButton: Color(0xFF15171C),
    banner: Color(0xFFFFFFFF),
    onBanner: Color(0xFF1C1C1E),
    bannerBorder: Color(0x00000000),
    cardBorder: Color(0x00000000),
    homeHeaderBackground: Color(0xFF000000),
    walletCardBackground: Color(0xFF1C1C1E),
    background: Color(0xFF000000),
    surface: Color(0xFF1C1C1E),
    surfaceContainer: Color(0xFF2C2C2E),
    surfaceContainerHighest: Color(0xFF3C3C3E),
    surfaceBright: Color(0xFF48484A),
    onSurface: Color(0xFFFFFFFF),
    onSurfaceVariant: Color(0xFF8E8E93),
    inverseSurface: Color(0xFFFFFFFF),
    cardBackground: Color(0xFF2C2C2E),
    text: Color(0xFFFFFFFF),
    textMuted: Color(0xFF8E8E93),
    border: Color(0xFF58585A),
    outline: Color(0xFF58585A),
    outlineVariant: Color(0xFF3C3C3E),
    error: Color(0xFFFF453A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFF3D0000),
    success: Color(0xFF32D74B),
    onSuccess: Color(0xFFFFFFFF),
    warning: Color(0xFFFF9F0A),
    warningContainer: Color(0xFF3D2D00),
    info: Color(0xFF0A84FF),
    scrim: Color(0x26000000),
    overlay: Color(0x80000000),
    transparent: Color(0x00000000),
    surfaceFixed: Color(0xFFFFFFFF),
    onSurfaceFixed: Color(0xFF15171C),
    shimmerBase: Color(0xFF3C3C3E),
    shimmerHighlight: Color(0xFF48484A),
  );

  /// The "Field Manual" redesign preset (marketing prototype, Dec 2026).
  ///
  /// An opt-in palette: the app keeps [light] and [dark] as its live palettes.
  /// Every field the prototype does not name is interpolated or contrast-adjusted
  /// from the preset's core roles and marked `// derived`.
  static const fieldManualLight = AppColors(
    primary: Color(0xFFC50909),
    onPrimary: Color(0xFFFFFFFF),
    primaryFixed: Color(0xFFC50909),
    onPrimaryFixed: Color(0xFFFFFFFF),
    secondary: Color(0xFF15171C),
    onSecondary: Color(0xFFF5F4F0),
    secondaryFixed: Color(0xFF15171C),
    secondaryFixedDim: Color(0xFFBDB9AE),
    onSecondaryFixed: Color(0xFFF5F4F0),
    tertiary: Color(0xFFFFCC00),
    onTertiary: Color(0xFFFF9500),
    tertiaryContainer: Color(0xFFFFF4E6),
    bitcoinOrange: Color(0xFFF7931A),
    actionButton: Color(0xFF15171C),
    onActionButton: Color(0xFFF5F4F0),
    banner: Color(0xFF15171C),
    onBanner: Color(0xFFF5F4F0),
    bannerBorder: Color(0x00000000),
    cardBorder: Color(0x00000000),
    homeHeaderBackground: Color(0xFF15171C),
    walletCardBackground: Color(0xFFEBE9E3),
    background: Color(0xFFF5F4F0),
    surface: Color(0xFFEBE9E3),
    surfaceContainer: Color(0xFFEBE9E3),
    surfaceContainerHighest: Color(0xFFDDD9D0), // derived
    surfaceBright: Color(0xFFFFFFFF),
    onSurface: Color(0xFF15171C),
    onSurfaceVariant: Color(0xFF6B6C70),
    inverseSurface: Color(0xFF15171C),
    cardBackground: Color(0xFFEBE9E3),
    text: Color(0xFF15171C),
    textMuted: Color(0xFF6B6C70),
    border: Color(0xFFBDB9AE),
    outline: Color(0xFFBDB9AE),
    outlineVariant: Color(0xFFD8D5CC),
    error: Color(0xFFC50909),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFF6E2DF),
    success: Color(0xFF1D7A45),
    onSuccess: Color(0xFFFFFFFF),
    warning: Color(0xFFA65F00),
    warningContainer: Color(0xFFF8ECD6),
    info: Color(0xFF1F4FB8),
    scrim: Color(0x260E0F12),
    overlay: Color(0x800E0F12),
    transparent: Color(0x00000000),
    surfaceFixed: Color(0xFFF5F4F0),
    onSurfaceFixed: Color(0xFF15171C),
    shimmerBase: Color(0xFFE0DDD5), // derived
    shimmerHighlight: Color(0xFFF5F4F0),
  );

  /// The dark side of the "Field Manual" preset (marketing prototype, Dec 2026).
  ///
  /// See [fieldManualLight] for how the prototype's missing roles are derived.
  static const fieldManualDark = AppColors(
    primary: Color(0xFFC50909),
    onPrimary: Color(0xFFFFFFFF),
    primaryFixed: Color(0xFFC50909),
    onPrimaryFixed: Color(0xFFFFFFFF),
    secondary: Color(0xFFF5F4F0),
    onSecondary: Color(0xFF15171C),
    secondaryFixed: Color(0xFF15171C),
    secondaryFixedDim: Color(0xFF44464D),
    onSecondaryFixed: Color(0xFFF5F4F0),
    tertiary: Color(0xFFFFCC00),
    onTertiary: Color(0xFFFF9F0A),
    tertiaryContainer: Color(0xFF3D2D00),
    bitcoinOrange: Color(0xFFF7931A),
    actionButton: Color(0xFFF5F4F0),
    onActionButton: Color(0xFF15171C),
    banner: Color(0xFFF5F4F0),
    onBanner: Color(0xFF15171C),
    bannerBorder: Color(0x00000000),
    cardBorder: Color(0x00000000),
    homeHeaderBackground: Color(0xFF15171C),
    walletCardBackground: Color(0xFF1B1D22),
    // Pure black, like [dark]: on OLED panels only black pixels are switched
    // off, and a page-wide tinted grey costs battery for nothing. Panels and
    // cards keep [surface] so they still separate from the page.
    background: Color(0xFF000000),
    surface: Color(0xFF1B1D22),
    surfaceContainer: Color(0xFF1B1D22),
    surfaceContainerHighest: Color(0xFF25272D), // derived
    surfaceBright: Color(0xFF15171C),
    onSurface: Color(0xFFF5F4F0),
    onSurfaceVariant: Color(0xFF95958F),
    inverseSurface: Color(0xFFF5F4F0),
    cardBackground: Color(0xFF1B1D22),
    text: Color(0xFFF5F4F0),
    textMuted: Color(0xFF95958F),
    border: Color(0xFF44464D),
    outline: Color(0xFF44464D),
    outlineVariant: Color(0xFF2B2D33),
    error: Color(0xFFE0302A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFF3A1212),
    success: Color(0xFF4CC27A),
    onSuccess: Color(0xFF15171C),
    warning: Color(0xFFE39B2E),
    warningContainer: Color(0xFF33270F),
    info: Color(0xFF5B8DEF), // derived for contrast
    scrim: Color(0x260E0F12),
    overlay: Color(0x80000000),
    transparent: Color(0x00000000),
    surfaceFixed: Color(0xFFFFFFFF),
    onSurfaceFixed: Color(0xFF15171C),
    shimmerBase: Color(0xFF25272D), // derived
    shimmerHighlight: Color(0xFF2E3037), // derived
  );
}
