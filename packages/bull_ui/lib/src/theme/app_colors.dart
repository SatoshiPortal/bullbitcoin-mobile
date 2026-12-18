import 'package:material_ui/material_ui.dart';

class AppColors {
  // Primary colors
  final Color primary;
  final Color onPrimary;
  final Color primaryFixed;
  final Color onPrimaryFixed;

  /// Accessible brand-red text/icon colour (lifted in dark OLED mode for WCAG contrast).
  final Color primaryText;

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

  // Asset & network colors
  final Color bitcoinOrange;
  final Color liquidTeal;
  final Color torPurple;
  final Color arkSlate;
  final Color arkBlue;

  // Action buttons: the main wallet actions (Receive / Send)
  final Color actionButton;
  final Color onActionButton;

  // Banner: a card that asks for attention (e.g. the backup reminder)
  final Color banner;
  final Color onBanner;
  final Color bannerBorder;

  // Outline of a card that sits on the page (wallet cards, shortcuts)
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
  final Color textSecondary;
  final Color textMuted;

  /// Muted ink used on fixed dark surfaces (heroes, launch screens, ink blocks).
  final Color onSurfaceInkMuted;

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
  final Color successContainer;
  final Color warning;
  final Color warningContainer;
  final Color info;

  // Overlay colors
  final Color scrim;
  final Color overlay;
  final Color sheetBackground;
  final Color sheetEdge;
  final Color sheetScrim;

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

  /// Field Manual light palette: warm paper background with crisp white cards
  /// and deep ink typography.
  static const light = AppColors(
    primary: Color(0xFFC50909),
    onPrimary: Color(0xFFFFFFFF),
    primaryFixed: Color(0xFFC50909),
    onPrimaryFixed: Color(0xFFFFFFFF),
    primaryText: Color(0xFFC50909),
    secondary: Color(0xFF15171C),
    onSecondary: Color(0xFFF5F4F0),
    secondaryFixed: Color(0xFF15171C),
    secondaryFixedDim: Color(0xFFBDB9AE),
    onSecondaryFixed: Color(0xFFF5F4F0),
    tertiary: Color(0xFFA65F00),
    onTertiary: Color(0xFFA65F00),
    tertiaryContainer: Color(0xFFF8ECD6),
    bitcoinOrange: Color(0xFFF7931A),
    liquidTeal: Color(0xFF2FA7A0),
    torPurple: Color(0xFF7D4698),
    arkSlate: Color(0xFF34363E),
    arkBlue: Color(0xFF174A9B),
    actionButton: Color(0xFF15171C),
    onActionButton: Color(0xFFF5F4F0),
    banner: Color(0xFF15171C),
    onBanner: Color(0xFFF5F4F0),
    bannerBorder: Color(0x00000000),
    cardBorder: Color(0xFFD8D5CC),
    homeHeaderBackground: Color(0xFF15171C),
    walletCardBackground: Color(0xFFFFFFFF),
    background: Color(0xFFF5F4F0),
    surface: Color(0xFFEBE9E3),
    surfaceContainer: Color(0xFFEBE9E3),
    surfaceContainerHighest: Color(0xFFD8D5CC),
    surfaceBright: Color(0xFFFFFFFF),
    onSurface: Color(0xFF15171C),
    onSurfaceVariant: Color(0xFF6B6C70),
    inverseSurface: Color(0xFF15171C),
    cardBackground: Color(0xFFFFFFFF),
    text: Color(0xFF15171C),
    textSecondary: Color(0xFF3A3C42),
    textMuted: Color(0xFF6B6C70),
    onSurfaceInkMuted: Color(0xFFA3A29C),
    border: Color(0xFFBDB9AE),
    outline: Color(0xFFBDB9AE),
    outlineVariant: Color(0xFFD8D5CC),
    error: Color(0xFFC50909),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFF6E2DF),
    success: Color(0xFF1D7A45),
    onSuccess: Color(0xFFFFFFFF),
    successContainer: Color(0xFFDFEFE4),
    warning: Color(0xFFA65F00),
    warningContainer: Color(0xFFF8ECD6),
    info: Color(0xFF1F4FB8),
    scrim: Color(0x26000000),
    overlay: Color(0x80000000),
    sheetBackground: Color(0xFFF5F4F0),
    sheetEdge: Color(0x00000000),
    sheetScrim: Color.from(alpha: 0.45, red: 0, green: 0, blue: 0),
    transparent: Color(0x00000000),
    surfaceFixed: Color(0xFFF5F4F0),
    onSurfaceFixed: Color(0xFF15171C),
    shimmerBase: Color(0xFFD8D5CC),
    shimmerHighlight: Color(0xFFEBE9E3),
  );

  /// Field Manual dark OLED palette: pure `#000000` background with lifted
  /// dark surfaces and WCAG-lifted `primaryText` (`#FF5A4E`).
  static const dark = AppColors(
    primary: Color(0xFFC50909),
    onPrimary: Color(0xFFFFFFFF),
    primaryFixed: Color(0xFFC50909),
    onPrimaryFixed: Color(0xFFFFFFFF),
    primaryText: Color(0xFFFF5A4E),
    secondary: Color(0xFFF5F4F0),
    onSecondary: Color(0xFF15171C),
    secondaryFixed: Color(0xFF15171C),
    secondaryFixedDim: Color(0xFF3E4048),
    onSecondaryFixed: Color(0xFFF5F4F0),
    tertiary: Color(0xFFE39B2E),
    onTertiary: Color(0xFFE39B2E),
    tertiaryContainer: Color(0xFF33270F),
    bitcoinOrange: Color(0xFFF7931A),
    liquidTeal: Color(0xFF2FA7A0),
    torPurple: Color(0xFFC79BFF),
    arkSlate: Color(0xFF34363E),
    arkBlue: Color(0xFF123773),
    actionButton: Color(0xFFF5F4F0),
    onActionButton: Color(0xFF15171C),
    banner: Color(0xFF1E2026),
    onBanner: Color(0xFFF5F4F0),
    bannerBorder: Color(0xFF3E4048),
    cardBorder: Color(0xFF26282F),
    homeHeaderBackground: Color(0xFF000000),
    walletCardBackground: Color(0xFF14161B),
    background: Color(0xFF000000),
    surface: Color(0xFF181A20),
    surfaceContainer: Color(0xFF1E2026),
    surfaceContainerHighest: Color(0xFF2A2C34),
    surfaceBright: Color(0xFF14161B),
    onSurface: Color(0xFFF5F4F0),
    onSurfaceVariant: Color(0xFF95958F),
    inverseSurface: Color(0xFFF5F4F0),
    cardBackground: Color(0xFF14161B),
    text: Color(0xFFF5F4F0),
    textSecondary: Color(0xFFD2D0CA),
    textMuted: Color(0xFF95958F),
    onSurfaceInkMuted: Color(0xFF95958F),
    border: Color(0xFF3E4048),
    outline: Color(0xFF3E4048),
    outlineVariant: Color(0xFF26282F),
    error: Color(0xFFFF5A4E),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFF3A1212),
    success: Color(0xFF4CC27A),
    onSuccess: Color(0xFF000000),
    successContainer: Color(0xFF13291C),
    warning: Color(0xFFE39B2E),
    warningContainer: Color(0xFF33270F),
    info: Color(0xFF5C8AE6),
    scrim: Color(0x26000000),
    overlay: Color(0x80000000),
    sheetBackground: Color(0xFF000000),
    sheetEdge: Color(0xFF373738),
    // Dark card tone at 85%, rounded to the nearest 8-bit alpha.
    sheetScrim: Color(0xD914161B),
    transparent: Color(0x00000000),
    surfaceFixed: Color(0xFFF5F4F0),
    onSurfaceFixed: Color(0xFF15171C),
    shimmerBase: Color(0xFF1E2026),
    shimmerHighlight: Color(0xFF2A2C34),
  );
}
