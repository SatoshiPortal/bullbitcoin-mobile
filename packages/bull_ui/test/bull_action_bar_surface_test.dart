import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final themeType in [AppThemeType.light, AppThemeType.dark]) {
    testWidgets(
      'BullActionBarSurface uses OLED black on scene and theme background off scene ($themeType)',
      (tester) async {
        final theme = AppTheme.themeData(themeType);
        final themeColors = theme.extension<BullTheme>();
        final darkColors = AppTheme.themeData(AppThemeType.dark)
            .extension<BullTheme>();

        for (final onScene in [true, false]) {
          late BuildContext childContext;
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                bottomNavigationBar: BullActionBarSurface(
                  onScene: onScene,
                  child: Builder(
                    builder: (context) {
                      childContext = context;
                      return const Text('Action');
                    },
                  ),
                ),
              ),
            ),
          );
          final surface = tester.widget<ColoredBox>(
            find
                .descendant(
                  of: find.byType(BullActionBarSurface),
                  matching: find.byType(ColoredBox),
                )
                .first,
          );
          expect(
            surface.color,
            onScene ? AppColors.dark.background : themeColors?.background,
          );
          expect(
            childContext.bull.text,
            onScene ? darkColors?.text : themeColors?.text,
          );
          expect(
            find.descendant(
              of: find.byType(BullActionBarSurface),
              matching: find.byType(PhysicalModel),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byType(BullActionBarSurface),
              matching: find.byType(Divider),
            ),
            findsNothing,
          );
        }
      },
    );
  }

  for (final onScene in [true, false]) {
    testWidgets(
      'BullActionBarSurface reaches the screen bottom and keeps its child '
      'above a 30 dp inset (onScene: $onScene)',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(AppThemeType.light),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(padding: const EdgeInsets.only(bottom: 30)),
                child: Scaffold(
                  bottomNavigationBar: BullActionBarSurface(
                    onScene: onScene,
                    child: const SizedBox(
                      key: ValueKey('bar-child'),
                      height: 48,
                      width: 200,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final surface = find
            .descendant(
              of: find.byType(BullActionBarSurface),
              matching: find.byType(ColoredBox),
            )
            .first;
        expect(tester.getRect(surface).bottom, 800);
        final child = tester.getRect(find.byKey(const ValueKey('bar-child')));
        expect(child.bottom, lessThanOrEqualTo(800 - 30));
        expect(child.height, greaterThanOrEqualTo(48));
      },
    );
  }
}
