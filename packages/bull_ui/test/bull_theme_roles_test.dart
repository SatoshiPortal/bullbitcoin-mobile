import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (type, colors) in [
    (AppThemeType.light, AppColors.light),
    (AppThemeType.dark, AppColors.dark),
  ]) {
    test('app theme projects the Field Manual and semantic roles ($type)', () {
      final bull = AppTheme.themeData(type).extension<BullTheme>();
      expect(bull?.actionButton, colors.actionButton);
      expect(bull?.onActionButton, colors.onActionButton);
      expect(bull?.cardBorder, colors.cardBorder);
      expect(bull?.textSecondary, colors.textSecondary);
      expect(bull?.primaryText, colors.primaryText);
      expect(bull?.successContainer, colors.successContainer);
      expect(bull?.liquidTeal, colors.liquidTeal);
      expect(bull?.torPurple, colors.torPurple);
      expect(bull?.arkSlate, colors.arkSlate);
      expect(bull?.onSurfaceInkMuted, colors.onSurfaceInkMuted);
    });
  }

  test('dark theme uses pure OLED black background and lifted primaryText', () {
    expect(AppColors.dark.background, const Color(0xFF000000));
    expect(AppColors.dark.primaryText, const Color(0xFFFF5A4E));
    expect(AppColors.light.background, const Color(0xFFF5F4F0));
  });

  test('lerp blends the action and card border roles', () {
    final to = testBullTheme.copyWith(
      actionButton: const Color(0xFFFFFFFF),
      onActionButton: const Color(0xFF000000),
      cardBorder: const Color(0xFF1E2A25),
    );
    final half = testBullTheme.lerp(to, 0.5);
    expect(
      half.actionButton,
      Color.lerp(testBullTheme.actionButton, to.actionButton, 0.5),
    );
    expect(
      half.onActionButton,
      Color.lerp(testBullTheme.onActionButton, to.onActionButton, 0.5),
    );
    expect(
      half.cardBorder,
      Color.lerp(testBullTheme.cardBorder, to.cardBorder, 0.5),
    );
  });
}
