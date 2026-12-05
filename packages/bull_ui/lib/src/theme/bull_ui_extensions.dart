import 'package:bull_ui/src/theme/app_colors.dart';
import 'package:bull_ui/src/theme/bull_button_style.dart';
import 'package:bull_ui/src/theme/bull_header_style.dart';
import 'package:bull_ui/src/theme/bull_keypad_colors.dart';
import 'package:bull_ui/src/theme/bull_palette.dart';
import 'package:bull_ui/src/theme/bull_segmented_style.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/theme/payment_animation_palette.dart';
import 'package:material_ui/material_ui.dart';

/// Every theme extension `bull_ui` components read, for a [ThemeData] of [brightness] whose palette is [colors].
///
/// Register the whole list in `ThemeData.extensions`, so a new extension reaches the app, the catalogue and the tests at once. `palette` is the `AppColors` record the theme was built from, defaulting to `BullPalette.defaultFor(brightness)`; [shapes], [typography] and [headerStyle] default to Bull's values, and [segmentedStyle] to [BullSegmentedStyle.standard] for [colors] and [brightness].
List<ThemeExtension<dynamic>> bullUiExtensions({
  required BullTheme colors,
  required Brightness brightness,
  AppColors? palette,
  BullShapes shapes = BullShapes.standard,
  BullTypography typography = BullTypography.standard,
  BullHeaderStyle headerStyle = BullHeaderStyle.standard,
  BullButtonStyle buttonStyle = BullButtonStyle.standard,
  BullSegmentedStyle? segmentedStyle,
}) => [
  BullPalette(palette ?? BullPalette.defaultFor(brightness)),
  colors,
  shapes,
  typography,
  headerStyle,
  BullKeypadColors.of(brightness),
  PaymentAnimationPalette.standard,
  buttonStyle,
  segmentedStyle ??
      BullSegmentedStyle.standard(colors, dark: brightness == Brightness.dark),
];
