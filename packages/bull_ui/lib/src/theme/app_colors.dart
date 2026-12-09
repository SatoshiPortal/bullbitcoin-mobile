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
    primary: Color(0xFF315B5A),
    onPrimary: Color(0xFFFFFFFF),
    primaryFixed: Color(0xFF315B5A),
    onPrimaryFixed: Color(0xFFFFFFFF),
    secondary: Color(0xFF1D1D1D),
    onSecondary: Color(0xFFFFFFFF),
    secondaryFixed: Color(0xFF1D1D1D),
    secondaryFixedDim: Color(0xFFCFD9E2),
    onSecondaryFixed: Color(0xFFFFFFFF),
    tertiary: Color(0xFFFFCC00),
    onTertiary: Color(0xFFE08848),
    tertiaryContainer: Color(0xFFFFF4E6),
    bitcoinOrange: Color(0xFFF7931A),
    actionButton: Color(0xFFE08848),
    onActionButton: Color(0xFF1D1D1D),
    banner: Color(0xFFFBEDE1),
    onBanner: Color(0xFF1D1D1D),
    bannerBorder: Color(0x66E08848),
    cardBorder: Color(0xFFDCE4DE),
    homeHeaderBackground: Color(0xFF2D5655),
    walletCardBackground: Color(0xFFFFFFFF),
    background: Color(0xFFF2F5F1),
    surface: Color(0xFFFFFFFF),
    surfaceContainer: Color(0xFFE6EBEF),
    surfaceContainerHighest: Color(0xFFCFD9E2),
    surfaceBright: Color(0xFFFFFFFF),
    onSurface: Color(0xFF1D1D1D),
    onSurfaceVariant: Color(0xFF939AA4),
    inverseSurface: Color(0xFF1D1D1D),
    cardBackground: Color(0xFFFFFFFF),
    text: Color(0xFF1D1D1D),
    textMuted: Color(0xFF939AA4),
    border: Color(0xFFDCE4DE),
    outline: Color(0xFFDCE4DE),
    outlineVariant: Color(0xFFE6EBEF),
    error: Color(0xFFFF2301),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFEBEE),
    success: Color(0xFF459C0B),
    onSuccess: Color(0xFFFFFFFF),
    warning: Color(0xFFFF7E1C),
    warningContainer: Color(0xFFFFF4E6),
    info: Color(0xFF3553FF),
    scrim: Color(0x26000000),
    overlay: Color(0x80000000),
    transparent: Color(0x00000000),
    surfaceFixed: Color(0xFFFFFFFF),
    onSurfaceFixed: Color(0xFF000000),
    shimmerBase: Color(0xFFEDECE1),
    shimmerHighlight: Color(0xFFFFFFFF),
  );

  static const dark = AppColors(
    primary: Color(0xFF467F7E),
    onPrimary: Color(0xFFFFFFFF),
    primaryFixed: Color(0xFF315B5A),
    onPrimaryFixed: Color(0xFFFFFFFF),
    secondary: Color(0xFFFFFFFF),
    onSecondary: Color(0xFF1D1D1D),
    secondaryFixed: Color(0xFF1D1D1D),
    secondaryFixedDim: Color(0xFF404040),
    onSecondaryFixed: Color(0xFFFFFFFF),
    tertiary: Color(0xFFFFCC00),
    onTertiary: Color(0xFFE8955A),
    tertiaryContainer: Color(0xFF3D2D00),
    bitcoinOrange: Color(0xFFF7931A),
    actionButton: Color(0xFFE8955A),
    onActionButton: Color(0xFF1D1D1D),
    banner: Color(0xFF000000),
    onBanner: Color(0xFFFFFFFF),
    bannerBorder: Color(0x66E8955A),
    cardBorder: Color(0xFF1E2A25),
    homeHeaderBackground: Color(0xFF000000),
    walletCardBackground: Color(0xFF000000),
    background: Color(0xFF000000),
    surface: Color(0xFF1A1A1A),
    surfaceContainer: Color(0xFF262626),
    surfaceContainerHighest: Color(0xFF3C3C3E),
    surfaceBright: Color(0xFF262626),
    onSurface: Color(0xFFFFFFFF),
    onSurfaceVariant: Color(0xFF999999),
    inverseSurface: Color(0xFFFFFFFF),
    cardBackground: Color(0xFF000000),
    text: Color(0xFFFFFFFF),
    textMuted: Color(0xFF8E8E93),
    border: Color(0xFF1E2A25),
    outline: Color(0xFF58585A),
    outlineVariant: Color(0xFF2A2A2A),
    error: Color(0xFFFF5252),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFF3D0000),
    success: Color(0xFF4CB85C),
    onSuccess: Color(0xFFFFFFFF),
    warning: Color(0xFFFF7E1C),
    warningContainer: Color(0xFF3D2D00),
    info: Color(0xFF5C9CFF),
    scrim: Color(0x26000000),
    overlay: Color(0xD9000000),
    transparent: Color(0x00000000),
    surfaceFixed: Color(0xFFFFFFFF),
    onSurfaceFixed: Color(0xFF000000),
    shimmerBase: Color(0xFF262626),
    shimmerHighlight: Color(0xFF1A1A1A),
  );
}
