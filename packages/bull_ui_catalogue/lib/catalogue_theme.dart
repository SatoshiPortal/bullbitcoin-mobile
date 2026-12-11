import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Catalogue-local sample palettes for the theme addon, aligned with the
/// Field Manual Light & Dark OLED palette.
class CatalogueColors {
  const CatalogueColors._();

  static const BullTheme light = BullTheme(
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
    actionButton: Color(0xFF15171C),
    onActionButton: Color(0xFFF5F4F0),
    cardBorder: Color(0xFFD8D5CC),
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
    successContainer: Color(0xFFDFEFE4),
    warning: Color(0xFFA65F00),
    warningContainer: Color(0xFFF8ECD6),
    info: Color(0xFF1F4FB8),
    scrim: Color(0x26000000),
    overlay: Color(0x80000000),
    transparent: Color(0x00000000),
    surfaceFixed: Color(0xFFF5F4F0),
    onSurfaceFixed: Color(0xFF15171C),
    shimmerBase: Color(0xFFD8D5CC),
    shimmerHighlight: Color(0xFFEBE9E3),
  );

  static const BullTheme dark = BullTheme(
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
    actionButton: Color(0xFFF5F4F0),
    onActionButton: Color(0xFF15171C),
    cardBorder: Color(0xFF26282F),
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
    successContainer: Color(0xFF13291C),
    warning: Color(0xFFE39B2E),
    warningContainer: Color(0xFF33270F),
    info: Color(0xFF5C8AE6),
    scrim: Color(0x26000000),
    overlay: Color(0x80000000),
    transparent: Color(0x00000000),
    surfaceFixed: Color(0xFFF5F4F0),
    onSurfaceFixed: Color(0xFF15171C),
    shimmerBase: Color(0xFF1E2026),
    shimmerHighlight: Color(0xFF2A2C34),
  );
}

/// Builds a Material [ThemeData] carrying the [BullTheme] extension, matching
/// how the app wires `bull_ui` (extension on `ThemeData.extensions`). Components
/// read their colours via `context.bull`, so the extension is what matters.
ThemeData catalogueThemeData(Brightness brightness) {
  final bull = brightness == Brightness.dark
      ? CatalogueColors.dark
      : CatalogueColors.light;
  final typography = BullTypography.standard.resolved(bull.text);
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: BullTypography.fontFamily,
    textTheme: typography.toTextTheme(),
    extensions: bullUiExtensions(
      colors: bull,
      brightness: brightness,
      typography: typography,
    ),
    colorScheme: ColorScheme.fromSeed(
      seedColor: bull.primary,
      brightness: brightness,
      primary: bull.primary,
    ),
    scaffoldBackgroundColor: bull.background,
    canvasColor: bull.cardBackground,
  );
}
