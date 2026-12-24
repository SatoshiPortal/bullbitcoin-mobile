import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:backups_pages/backups_pages.dart' show PhysicalBackupPage;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppBar, MaterialApp, Scaffold;

void main() {
  Widget wrapTheme(AppThemeType type, Widget child) => MaterialApp(
    theme: AppTheme.themeData(type),
    localizationsDelegates: bullUiLocalizationsDelegates,
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('PhysicalBackupPage paints the themed background', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapTheme(
        AppThemeType.dark,
        PhysicalBackupPage(appBar: AppBar(), body: const Text('Words')),
      ),
    );
    final scaffold = tester.widget<Scaffold>(
      find.descendant(
        of: find.byType(PhysicalBackupPage),
        matching: find.byType(Scaffold),
      ),
    );
    expect(scaffold.backgroundColor, AppColors.dark.background);
  });
}
