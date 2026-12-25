import 'dart:math' as math;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  for (final (type, colors) in [
    (AppThemeType.light, AppColors.light),
    (AppThemeType.dark, AppColors.dark),
  ]) {
    test('app theme projects the Field Manual and semantic roles ($type)', () {
      final bull = AppTheme.themeData(type).extension<BullTheme>();
      expect(bull?.actionButton, colors.actionButton);
      expect(bull?.onActionButton, colors.onActionButton);
      expect(bull?.banner, colors.banner);
      expect(bull?.onBanner, colors.onBanner);
      expect(bull?.bannerBorder, colors.bannerBorder);
      expect(bull?.background, colors.background);
      expect(bull?.cardBackground, colors.cardBackground);
      expect(bull?.cardBorder, colors.cardBorder);
      expect(bull?.homeHeaderBackground, colors.homeHeaderBackground);
      expect(bull?.onPrimaryFixed, colors.onPrimaryFixed);
      expect(bull?.textSecondary, colors.textSecondary);
      expect(bull?.textMuted, colors.textMuted);
      expect(bull?.transparent, colors.transparent);
      expect(bull?.primaryText, colors.primaryText);
      expect(bull?.onSuccess, colors.onSuccess);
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
    expect(AppColors.dark.onError, const Color(0xFFFFFFFF));
    expect(AppColors.light.background, const Color(0xFFF5F4F0));
  });

  test('semantic foreground/background pairs meet WCAG AA contrast', () {
    // Known limit, kept on the Field Manual colours: white `onError` on the dark
    // `error` (#FF5A4E) is about 3.1:1, below AA for body text, so it is not
    // asserted. It affects the on-error badges and `BullButton.danger`.
    expect(
      _contrastRatio(AppColors.light.onSuccess, AppColors.light.success),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(AppColors.dark.onSuccess, AppColors.dark.success),
      greaterThanOrEqualTo(4.5),
    );
    for (final surface in [
      AppColors.dark.background,
      AppColors.dark.surface,
      AppColors.dark.cardBackground,
    ]) {
      expect(
        _contrastRatio(AppColors.dark.primaryText, surface),
        greaterThanOrEqualTo(4.5),
      );
    }
    expect(
      _contrastRatio(AppColors.dark.warning, AppColors.dark.warningContainer),
      greaterThanOrEqualTo(4.5),
    );
  });

  test(
    'copyWith and lerp handle action, banner, header, and success roles',
    () {
      final to = testBullTheme.copyWith(
        actionButton: const Color(0xFFFFFFFF),
        onActionButton: const Color(0xFF000000),
        banner: const Color(0xFF102030),
        onBanner: const Color(0xFFE0E0E0),
        bannerBorder: const Color(0xFF405060),
        cardBorder: const Color(0xFF1E2A25),
        homeHeaderBackground: const Color(0xFF010203),
        onSuccess: const Color(0xFF000000),
      );
      expect(to.banner, const Color(0xFF102030));
      expect(to.onBanner, const Color(0xFFE0E0E0));
      expect(to.bannerBorder, const Color(0xFF405060));
      expect(to.homeHeaderBackground, const Color(0xFF010203));
      expect(to.onSuccess, const Color(0xFF000000));

      final half = testBullTheme.lerp(to, 0.5);
      expect(
        half.actionButton,
        Color.lerp(testBullTheme.actionButton, to.actionButton, 0.5),
      );
      expect(
        half.onActionButton,
        Color.lerp(testBullTheme.onActionButton, to.onActionButton, 0.5),
      );
      expect(half.banner, Color.lerp(testBullTheme.banner, to.banner, 0.5));
      expect(
        half.onBanner,
        Color.lerp(testBullTheme.onBanner, to.onBanner, 0.5),
      );
      expect(
        half.bannerBorder,
        Color.lerp(testBullTheme.bannerBorder, to.bannerBorder, 0.5),
      );
      expect(
        half.cardBorder,
        Color.lerp(testBullTheme.cardBorder, to.cardBorder, 0.5),
      );
      expect(
        half.homeHeaderBackground,
        Color.lerp(
          testBullTheme.homeHeaderBackground,
          to.homeHeaderBackground,
          0.5,
        ),
      );
      expect(
        half.onSuccess,
        Color.lerp(testBullTheme.onSuccess, to.onSuccess, 0.5),
      );
    },
  );
}
