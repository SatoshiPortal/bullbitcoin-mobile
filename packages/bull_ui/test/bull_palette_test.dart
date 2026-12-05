import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('bullUiExtensions registers the palette before the colours', () {
    final light = bullUiExtensions(
      colors: testBullTheme,
      brightness: Brightness.light,
    );
    expect(light.first, isA<BullPalette>());
    expect((light.first as BullPalette).colors, same(AppColors.light));

    final dark = bullUiExtensions(
      colors: testBullTheme,
      brightness: Brightness.dark,
    );
    expect((dark.first as BullPalette).colors, same(AppColors.dark));
  });

  test('bullUiExtensions keeps the palette the theme passes', () {
    final extensions = bullUiExtensions(
      colors: testBullTheme,
      brightness: Brightness.dark,
      palette: AppColors.fieldManualLight,
    );
    expect(
      (extensions.first as BullPalette).colors,
      AppColors.fieldManualLight,
    );
  });

  for (final type in AppThemeType.values) {
    testWidgets('context.appColors follows the ${type.name} preset palette', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.fieldManual(type),
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final expected = type == AppThemeType.dark
          ? AppColors.fieldManualDark
          : AppColors.fieldManualLight;
      expect(context.bullPalette.colors, same(expected));
      expect(context.appColors, same(expected));
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'context.appColors falls back to the $brightness palette when absent',
      (tester) async {
        late BuildContext context;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        );
        expect(Theme.of(context).extension<BullPalette>(), isNull);
        expect(context.appColors, same(BullPalette.defaultFor(brightness)));
      },
    );
  }

  test('BullPalette lerp switches palette at the midpoint', () {
    const light = BullPalette(AppColors.fieldManualLight);
    const dark = BullPalette(AppColors.fieldManualDark);
    expect(light.lerp(dark, 0.49).colors, same(AppColors.fieldManualLight));
    expect(light.lerp(dark, 0.5).colors, same(AppColors.fieldManualDark));
    expect(dark.lerp(light, 0.1).colors, same(AppColors.fieldManualDark));
    expect(light.lerp(dark, 0.9).colors, same(AppColors.fieldManualDark));
    expect(light.lerp(null, 0.9).colors, same(AppColors.fieldManualLight));
  });

  test('BullPalette copyWith replaces the palette', () {
    const palette = BullPalette(AppColors.fieldManualLight);
    expect(palette.copyWith().colors, AppColors.fieldManualLight);
    expect(
      palette.copyWith(colors: AppColors.fieldManualDark).colors,
      AppColors.fieldManualDark,
    );
  });
}
