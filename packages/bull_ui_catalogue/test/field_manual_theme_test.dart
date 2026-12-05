import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui_catalogue/catalogue_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final brightness in Brightness.values) {
    final preset = brightness == Brightness.dark
        ? AppColors.fieldManualDark
        : AppColors.fieldManualLight;

    testWidgets(
      'catalogue $brightness projects the Field Manual preset exactly',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: catalogueFieldManualThemeData(brightness),
            home: Builder(
              builder: (context) {
                expect(Theme.of(context).brightness, brightness);
                expect(context.appColors, same(preset));
                expect(context.bullPalette.colors, same(preset));
                expect(context.bullShapes, same(BullShapes.fieldManual));
                expect(
                  context.bullType.display.fontFamily,
                  BullTypography.brandFamily,
                );
                expect(context.bullType.display.fontSize, 60);
                expect(
                  context.bullType.body.fontFamily,
                  BullTypography.fontFamily,
                );
                expect(
                  Theme.of(context).textTheme,
                  context.bullType.toTextTheme(),
                );
                return const SizedBox();
              },
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
