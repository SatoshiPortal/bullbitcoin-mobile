import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'src/theme/app_theme.dart';

export 'src/inputs/bull_qr_viewfinder.dart'
    show QrViewfinderPainter, QrViewfinderStaticPainter;

/// A text assertion that checks the spoken amount rather than casing its
/// visual unit run. Pass this to `find.byWidgetPredicate`.
bool bullAmountHasLabel(Widget widget, String label) =>
    widget is Text && (widget.semanticsLabel ?? widget.data) == label;

/// Minimal [BullTheme] for widget tests. A bare `MaterialApp` would crash
/// `context.bull` (the accessor force-unwraps the extension), so every test
/// wraps its widget in this.
const testBullTheme = BullTheme(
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

/// The resolved type scale used by the test theme and its Material projection.
final testBullTypography = BullTypography.standard.resolved(testBullTheme.text);

/// Every theme extension `bull_ui` components read, for tests that build their
/// own `ThemeData`: `ThemeData(extensions: testBullExtensions)`.
final testBullExtensions = bullUiExtensions(
  colors: testBullTheme,
  brightness: Brightness.light,
  typography: testBullTypography,
);

/// The real light or OLED theme for tests that cover contrast or app chrome.
/// Prefer [testBullExtensions] when the test does not depend on those tokens.
ThemeData testBullThemeData(Brightness brightness) => AppTheme.themeData(
  brightness == Brightness.dark ? AppThemeType.dark : AppThemeType.light,
);

/// Wraps [child] in a `MaterialApp` carrying [testBullExtensions] and any
/// feature-owned [localizationsDelegates] the child needs.
Widget wrapWithTheme(
  Widget child, {
  List<LocalizationsDelegate<dynamic>> localizationsDelegates = const [],
}) {
  return MaterialApp(
    theme: ThemeData(
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: testBullTheme.primary,
        selectionHandleColor: testBullTheme.primary,
        selectionColor: testBullTheme.primary.withValues(alpha: 0.3),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: testBullTheme.sheetBackground,
        modalBackgroundColor: testBullTheme.sheetBackground,
        modalBarrierColor: testBullTheme.sheetScrim,
        constraints: const BoxConstraints(minWidth: double.infinity),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(BullShapes.standard.sheet),
          ),
        ),
        elevation: 0,
        modalElevation: 0,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: testBullTheme.cardBackground,
        border: WidgetStateInputBorder.resolveWith(
          (states) => OutlineInputBorder(
            borderRadius: BorderRadius.circular(BullShapes.standard.input),
            borderSide: BorderSide(
              color: states.contains(WidgetState.error)
                  ? testBullTheme.error
                  : testBullTheme.border,
            ),
          ),
        ),
      ),
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    localizationsDelegates: localizationsDelegates.isEmpty
        ? bullUiLocalizationsDelegates
        : [...localizationsDelegates, ...bullUiLocalizationsDelegates],
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}
