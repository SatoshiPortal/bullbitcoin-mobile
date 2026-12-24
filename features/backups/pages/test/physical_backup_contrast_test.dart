import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:backups_pages/backups_pages.dart'
    show BackupsLocalizations, PhysicalBackupInstructions, PhysicalBackupPage;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppBar, Brightness, ExcludeSemantics, MaterialApp, Scaffold;

void main() {
  Widget wrapTheme(Brightness brightness, Widget child) => MaterialApp(
    theme: testBullThemeData(brightness),
    localizationsDelegates: [
      BackupsLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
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

  testWidgets(
    'write-down and challenge render their own instructions around the same opaque slot',
    (tester) async {
      final semantics = tester.ensureSemantics();
      const slot = ExcludeSemantics(child: Text('Synthetic sealed slot'));
      Future<void> pump(Widget body) => tester.pumpWidget(
        wrapTheme(
          Brightness.dark,
          PhysicalBackupPage(appBar: AppBar(), body: body),
        ),
      );

      try {
        await pump(const PhysicalBackupInstructions(sealedContent: slot));
        final loc = BackupsLocalizations.of(
          tester.element(find.byType(PhysicalBackupPage)),
        );
        expect(find.text(loc.testBackupWriteDownPhrase), findsOneWidget);
        expect(find.text(loc.testBackupStoreItSafe), findsOneWidget);
        expect(find.text('Synthetic sealed slot'), findsOneWidget);
        expect(find.bySemanticsLabel('Synthetic sealed slot'), findsNothing);

        await pump(
          PhysicalBackupPage.instructions(
            heading: loc.testBackupTapWordsInOrder,
            warning: loc.testBackupWhatIsWordNumber(2),
            sealedContent: slot,
          ),
        );
        expect(find.text(loc.testBackupWriteDownPhrase), findsNothing);
        expect(find.text(loc.testBackupTapWordsInOrder), findsOneWidget);
        expect(find.text(loc.testBackupWhatIsWordNumber(2)), findsOneWidget);
        expect(find.text('Synthetic sealed slot'), findsOneWidget);
        expect(find.bySemanticsLabel('Synthetic sealed slot'), findsNothing);
      } finally {
        semantics.dispose();
      }
    },
  );
}
