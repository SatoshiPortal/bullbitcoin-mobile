import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:backups_pages/backups_pages.dart' show PhysicalBackupPage;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppBar, Brightness, MaterialApp, Scaffold;

void main() {
  Widget wrapTheme(Brightness brightness, Widget child) => MaterialApp(
    theme: testBullThemeData(brightness),
    localizationsDelegates: bullUiLocalizationsDelegates,
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('PhysicalBackupPage paints the themed background', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapTheme(
        Brightness.dark,
        PhysicalBackupPage(appBar: AppBar(), body: const Text('Words')),
      ),
    );
    final screen = find.byType(PhysicalBackupPage);
    final scaffold = tester.widget<Scaffold>(
      find.descendant(of: screen, matching: find.byType(Scaffold)),
    );
    expect(scaffold.backgroundColor, tester.element(screen).bull.background);
  });
}
