import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final theme in [AppThemeType.dark, AppThemeType.light]) {
    testWidgets('uses the theme background in ${theme.name} mode', (
      tester,
    ) async {
      final themeData = AppTheme.themeData(theme);
      await tester.pumpWidget(
        MaterialApp(
          theme: themeData,
          home: const BullScaffold(body: SizedBox.shrink()),
        ),
      );

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, themeData.scaffoldBackgroundColor);
    });

    testWidgets('keeps an explicit background in ${theme.name} mode', (
      tester,
    ) async {
      final themeData = AppTheme.themeData(theme);
      final overrideColor = themeData.colorScheme.primary;
      await tester.pumpWidget(
        MaterialApp(
          theme: themeData,
          home: BullScaffold(
            backgroundColor: overrideColor,
            body: const SizedBox.shrink(),
          ),
        ),
      );

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, overrideColor);
    });
  }
}
