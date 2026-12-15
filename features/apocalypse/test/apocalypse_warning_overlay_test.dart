import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const title = 'Quantum apocalypse detected';
  const migrateCaption =
      'Uses the fastest fee: the move could be stolen until it confirms. You see the fee first.';
  const backupBody =
      'Turn on Data backup to pay lower fees from your Post-Apocalypse wallet.';

  Future<void> pumpOverlay(
    WidgetTester t, {
    bool active = true,
    bool hasOtherCoins = true,
    bool backup = false,
    VoidCallback? onMigrate,
    VoidCallback? onBackup,
    bool dismissed = false,
    VoidCallback? onDismiss,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: testBullExtensions,
          textTheme: testBullTypography.toTextTheme(),
        ),
        localizationsDelegates: const [
          apocalypseLocalizationsDelegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: const [Locale('en'), Locale('fr')],
        home: Scaffold(
          body: ApocalypseWarningOverlay(
            active: active,
            hasOtherCoins: hasOtherCoins,
            dataBackupEnabled: backup,
            dismissed: dismissed,
            onDismiss: onDismiss ?? () {},
            onMigrate: onMigrate,
            onTurnOnDataBackup: onBackup ?? () {},
            child: const Text('Home content'),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'shown with all text when active with coins and hides backup when on',
    (t) async {
      var migrated = 0;
      var openedBackup = 0;
      await pumpOverlay(
        t,
        onMigrate: () => migrated++,
        onBackup: () => openedBackup++,
      );
      for (final s in [
        title,
        'Your Post-Apocalypse wallet is safe: its payments now use post-quantum signatures.',
        'Coins in your other wallets are not safe. Sending from them is now off: migrate them to your Post-Apocalypse wallet.',
        'Migrate wallet',
        migrateCaption,
        backupBody,
        'Turn on Data backup',
        'Not now',
      ]) {
        expect(find.text(s), findsOneWidget);
      }
      await t.tap(find.text('Migrate wallet'));
      await t.tap(find.text('Turn on Data backup'));
      expect((migrated, openedBackup), (1, 1));
      await pumpOverlay(t, backup: true, onMigrate: () {});
      expect(find.text('Turn on Data backup'), findsNothing);
      expect(find.text(backupBody), findsNothing);
    },
  );

  testWidgets('hidden when inactive, empty, or without onMigrate', (t) async {
    await pumpOverlay(t, active: false);
    expect(find.text(title), findsNothing);
    await pumpOverlay(t, hasOtherCoins: false);
    expect(find.text(title), findsNothing);
    await pumpOverlay(t);
    expect(find.text(title), findsOneWidget);
    expect(find.text('Migrate wallet'), findsNothing);
    expect(find.text(migrateCaption), findsNothing);
  });

  test('shows only when active with other coins and not dismissed', () {
    for (final active in [false, true]) {
      for (final hasOtherCoins in [false, true]) {
        for (final dismissed in [false, true]) {
          expect(
            ApocalypseWarningOverlay.shows(
              active: active,
              hasOtherCoins: hasOtherCoins,
              dismissed: dismissed,
            ),
            active && hasOtherCoins && !dismissed,
          );
        }
      }
    }
  });

  testWidgets('hides while dismissed and calls onDismiss on Not now', (
    t,
  ) async {
    var dismissedCount = 0;
    await pumpOverlay(t, onDismiss: () => dismissedCount++);
    expect(find.text(title), findsOneWidget);
    await t.tap(find.text('Not now'));
    expect(dismissedCount, 1);
    await pumpOverlay(t, dismissed: true);
    expect(find.text(title), findsNothing);
    await pumpOverlay(t, dismissed: false);
    expect(find.text(title), findsOneWidget);
  });
}
