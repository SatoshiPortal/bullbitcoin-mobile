import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (type, colors) in [
    (AppThemeType.light, AppColors.light),
    (AppThemeType.dark, AppColors.dark),
  ]) {
    test('app theme projects the action and card border roles ($type)', () {
      final bull = AppTheme.themeData(type).extension<BullTheme>();
      expect(bull?.actionButton, colors.actionButton);
      expect(bull?.onActionButton, colors.onActionButton);
      expect(bull?.cardBorder, colors.cardBorder);
    });
  }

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
