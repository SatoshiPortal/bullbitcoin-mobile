import 'dart:math' as math;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  double contrast(Color foreground, Color background) {
    final a = foreground.computeLuminance();
    final b = background.computeLuminance();
    return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
  }

  test('the light keypad matches the app light palette', () {
    const keypad = BullKeypadColors.light;
    const colors = AppColors.light;
    expect(keypad.panel, colors.surfaceContainerHighest);
    expect(keypad.key, colors.cardBackground);
    expect(keypad.onKey, colors.onSurface);
    expect(keypad.functionKey, colors.outline);
    expect(keypad.onFunctionKey, colors.onSurface);
    expect(keypad.onFunctionKeyDisabled, colors.textMuted);
    expect(keypad.disabledGlyph, colors.onSurfaceInkMuted);
  });

  test('the dark keypad has independently tuned OLED colors', () {
    // OLED keypad colors are tuned to match the light keypad's contrast, not the app's dark palette.
    const keypad = BullKeypadColors.dark;
    expect(keypad.panel, const Color(0xFF2A2A2D));
    expect(keypad.key, const Color(0xFF000000));
    expect(keypad.onKey, const Color(0xFFEEEDE9));
    expect(keypad.functionKey, const Color(0xFF3E3E42));
    expect(keypad.onFunctionKey, const Color(0xFFEFEEEA));
    expect(keypad.onFunctionKeyDisabled, const Color(0xFF80807C));
    expect(keypad.disabledGlyph, const Color(0xFF4F4F4E));
  });

  test('dark keypad glyphs meet 3:1 contrast against the key and panel', () {
    const keypad = BullKeypadColors.dark;
    expect(contrast(keypad.onKey, keypad.key), greaterThanOrEqualTo(3));
    expect(contrast(keypad.onKey, keypad.panel), greaterThanOrEqualTo(3));
  });

  test('each app theme registers the keypad of its brightness', () {
    expect(
      AppTheme.themeData(AppThemeType.light).extension<BullKeypadColors>(),
      BullKeypadColors.light,
    );
    expect(
      AppTheme.themeData(AppThemeType.dark).extension<BullKeypadColors>(),
      BullKeypadColors.dark,
    );
  });
}
