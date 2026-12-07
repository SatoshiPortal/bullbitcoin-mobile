import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void expectSameScale(BullTypography actual, BullTypography expected) {
  for (final role in BullTextRole.values) {
    expect(actual.of(role), expected.of(role), reason: role.name);
  }
}

AppColors presetFor(AppThemeType type) => type == AppThemeType.dark
    ? AppColors.fieldManualDark
    : AppColors.fieldManualLight;

void main() {
  for (final type in AppThemeType.values) {
    final colors = presetFor(type);

    test('fieldManual(${type.name}) exposes the preset palette and shapes', () {
      final theme = AppTheme.fieldManual(type);
      expect(
        theme.brightness,
        type == AppThemeType.dark ? Brightness.dark : Brightness.light,
      );
      expect(theme.extension<BullPalette>()!.colors, same(colors));
      expect(theme.extension<BullShapes>(), same(BullShapes.fieldManual));
      expect(
        theme.extension<BullHeaderStyle>(),
        same(BullHeaderStyle.standard),
      );
      expect(theme.scaffoldBackgroundColor, colors.background);
      expect(theme.canvasColor, colors.cardBackground);
    });

    test('fieldManual(${type.name}) projects the preset type scale', () {
      final theme = AppTheme.fieldManual(type);
      final typography = theme.extension<BullTypography>()!;
      expectSameScale(
        typography,
        BullTypography.fieldManual.resolved(colors.text),
      );
      expect(theme.textTheme, typography.toTextTheme());
    });
  }

  test(
    'the Field Manual scale is Bebas Neue over Golos with a 12 px floor',
    () {
      const scale = BullTypography.fieldManual;
      expect(scale.display.fontFamily, BullTypography.brandFamily);
      expect(scale.headline.fontFamily, BullTypography.brandFamily);
      expect(scale.title.fontFamily, BullTypography.brandFamily);
      expect(scale.display.fontSize, 60);
      expect(scale.display.height, 0.95);
      expect(scale.display.fontWeight, FontWeight.w400);
      expect(scale.display.letterSpacing, 0.5);
      expect(scale.headline.fontSize, 40);
      expect(scale.title.fontSize, 30);
      expect(scale.subtitle.fontFamily, BullTypography.fontFamily);
      expect(scale.body.fontSize, 15);
      expect(scale.label.fontSize, 14);
      expect(scale.caption.fontSize, 12);
      for (final role in BullTextRole.values) {
        expect(
          scale.of(role).fontSize,
          greaterThanOrEqualTo(12),
          reason: role.name,
        );
      }
    },
  );

  test('the Field Manual shapes square every corner except the dot', () {
    const shapes = BullShapes.fieldManual;
    expect(shapes.button, 2);
    expect(shapes.key, 6);
    expect(shapes.card, 2);
    expect(shapes.input, 2);
    expect(shapes.checkbox, 2);
    expect(shapes.badge, 2);
    expect(shapes.chip, 2);
    expect(shapes.sheet, 2);
    expect(shapes.dot, 999);
  });

  // The page follows the app's own rule on both sides: pure black behind a
  // dark theme so OLED panels can switch those pixels off, pure white behind a
  // light one. Panels and cards keep their own surface, so the separation and
  // the legibility do not depend on the page being tinted.
  test('the Field Manual page is black or white, never tinted', () {
    expect(AppColors.fieldManualDark.background, const Color(0xFF000000));
    expect(AppColors.fieldManualLight.background, const Color(0xFFFFFFFF));
    expect(
      AppTheme.fieldManual(AppThemeType.dark).scaffoldBackgroundColor,
      const Color(0xFF000000),
    );
    expect(
      AppTheme.fieldManual(AppThemeType.light).scaffoldBackgroundColor,
      const Color(0xFFFFFFFF),
    );
  });

  // Proves the app is unchanged: the single-argument call still projects Bull's
  // live palette and standard scale, with no preset leaking in.
  for (final type in AppThemeType.values) {
    final colors = type == AppThemeType.dark ? AppColors.dark : AppColors.light;

    test(
      'themeData(${type.name}) still projects the app palette and scale',
      () {
        final theme = AppTheme.themeData(type);
        expect(
          theme.brightness,
          type == AppThemeType.dark ? Brightness.dark : Brightness.light,
        );
        expect(theme.extension<BullPalette>()!.colors, same(colors));
        expect(
          theme.extension<BullTypography>()!,
          isNot(same(BullTypography.fieldManual)),
        );
        expectSameScale(
          theme.extension<BullTypography>()!,
          BullTypography.standard.resolved(colors.text),
        );
        expect(theme.extension<BullShapes>(), same(BullShapes.standard));
        expect(
          theme.extension<BullHeaderStyle>(),
          same(BullHeaderStyle.standard),
        );
        expect(theme.scaffoldBackgroundColor, colors.background);
        expect(theme.cardTheme.shape, isA<RoundedRectangleBorder>());
        expect(
          (theme.cardTheme.shape! as RoundedRectangleBorder).borderRadius,
          BorderRadius.circular(BullShapes.standard.card),
        );
      },
    );
  }
}
