import 'package:backups/backups.dart';
import 'package:backups/testing.dart';
import 'package:backups_pages/backups_pages.dart'
    show BackupsLocalizations, BackupOptionsPage, lookupBackupsLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('keeps the options path and dispatches the physical mode', (
    tester,
  ) async {
    final selected = <String>[];
    final copy = lookupBackupsLocalizations(const Locale('en'));
    final feature = backupOptionsRoute(
      onStartPhysical: (_) => selected.add('start'),
      onVerifyPhysical: (_) => selected.add('verify'),
    );
    final router = GoRouter(
      initialLocation: '/settings/backup-settings',
      routes: [
        GoRoute(
          path: '/settings/backup-settings',
          builder: (context, _) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => BackupsNavigation.start(context),
                  child: const Text('Start'),
                ),
                TextButton(
                  onPressed: () => BackupsNavigation.verify(context),
                  child: const Text('Verify'),
                ),
              ],
            ),
          ),
          routes: [feature],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: [BackupsLocalizations.delegate],
        theme: ThemeData(extensions: testBullExtensions),
      ),
    );
    await tester.pumpAndSettle();

    for (final (button, title, mode) in [
      ('Start', copy.backupWalletTitle, 'start'),
      ('Verify', copy.testBackupTitle, 'verify'),
    ]) {
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      final options = tester.element(find.byType(BackupOptionsPage));
      expect(
        GoRouterState.of(options).uri.path,
        '/settings/backup-settings/backup-options',
      );
      // The kit renders uppercase without changing the accessible heading.
      expect(find.text(title.toUpperCase()), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.header == true &&
              widget.properties.label == title,
          description: 'top bar header $title',
        ),
        findsOneWidget,
      );
      final physical = find.bySemanticsLabel(
        RegExp(copy.backupWalletPhysicalBackupTitle),
      );
      await tester.tap(physical);
      expect(selected.last, mode);
      await tester.tap(find.text(copy.backupWalletHowToDecide));
      await tester.pumpAndSettle();
      expect(
        find.text(copy.backupWalletHowToDecideBackupModalTitle),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip(copy.closeDialogButton));
      await tester.pumpAndSettle();
      expect(
        find.text(copy.backupWalletHowToDecideBackupModalTitle),
        findsNothing,
      );
      router.pop();
      await tester.pumpAndSettle();
    }
    expect(selected, ['start', 'verify']);
  });
}
