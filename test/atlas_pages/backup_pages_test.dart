import 'package:bull_ui/app_theme.dart';
import 'package:all_seed_view_pages/all_seed_view_pages.dart'
    show AllSeedViewLocalizations, SeedViewerPage;
import 'package:backups_pages/backups_pages.dart'
    show
        BackupsLocalizations,
        BackupPageStatus,
        BackupSettingsPage,
        EncryptedVaultPage,
        PhysicalBackupInstructions,
        PhysicalBackupPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _semanticsTest(String description, WidgetTesterCallback run) {
  testWidgets(description, (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await run(tester);
    } finally {
      semantics.dispose();
    }
  });
}

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          ...bullUiLocalizationsDelegates,
          AllSeedViewLocalizations.delegate,
          BackupsLocalizations.delegate,
        ],
        theme: theme ?? ThemeData(extensions: testBullExtensions),
        home: page,
      ),
    );
  }

  BackupsLocalizations backups(WidgetTester tester, Type page) =>
      BackupsLocalizations.of(tester.element(find.byType(page)));

  AllSeedViewLocalizations seeds(WidgetTester tester) =>
      AllSeedViewLocalizations.of(tester.element(find.byType(SeedViewerPage)));

  Future<void> checkTargets(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  }

  _semanticsTest('backup settings displays independent statuses and actions', (
    tester,
  ) async {
    final actions = <String>[];
    await pump(
      tester,
      BackupSettingsPage(
        phrase: (
          status: BackupPageStatus.tested,
          onOpen: () => actions.add('start'),
        ),
        vault: (
          status: BackupPageStatus.unknown,
          onOpen: () => actions.add('vault'),
        ),
        onBack: () => actions.add('back'),
        onTest: () => actions.add('test'),
        onLabels: () => actions.add('labels'),
        onTransactions: () => actions.add('transactions'),
        historicalWarning: const Text('Historical backup'),
      ),
    );
    final copy = backups(tester, BackupSettingsPage);
    expect(
      find.bySemanticsLabel(
        RegExp(
          '${RegExp.escape(copy.backupSettingsPhysicalBackup)}\\s+${RegExp.escape(copy.backupSettingsTested)}',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp(
          '${RegExp.escape(copy.backupSettingsEncryptedVault)}\\s+${RegExp.escape(copy.coreScreensUnknown)}',
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('Historical backup'), findsOneWidget);
    expect(find.text(copy.backupSettingsViewVaultKey), findsNothing);
    expect(
      tester.getSemantics(
        find.bySemanticsLabel(copy.backupSettingsMoneySection),
      ),
      matchesSemantics(isHeader: true, label: copy.backupSettingsMoneySection),
    );
    await tester.tap(find.bySemanticsLabel(copy.backupSettingsTestBackup));
    await tester.tap(find.byTooltip('Back'));
    expect(actions, ['test', 'back']);
    await checkTargets(tester);
  });

  _semanticsTest('seed viewer reports reveal without carrying a seed', (
    tester,
  ) async {
    var revealed = false;
    await pump(
      tester,
      SeedViewerPage(onReveal: () => revealed = true, onBack: () {}),
    );
    await tester.tap(
      find.bySemanticsLabel(seeds(tester).allSeedViewShowSeedsButton),
    );
    expect(revealed, isTrue);
    expect(
      find.bySemanticsLabel(seeds(tester).allSeedViewShowSeedsButton),
      findsOneWidget,
    );
    await checkTargets(tester);
  });

  _semanticsTest('an empty inventory never offers reveal', (tester) async {
    await pump(tester, const SeedViewerPage(empty: true));
    expect(
      find.bySemanticsLabel(seeds(tester).allSeedViewNoSeedsFound),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(seeds(tester).allSeedViewShowSeedsButton),
      findsNothing,
    );
    await checkTargets(tester);
  });

  _semanticsTest(
    'physical backup arranges the sealed slot and the next action',
    (tester) async {
      var next = 0;
      await pump(
        tester,
        PhysicalBackupPage(
          appBar: AppBar(title: const Text('Test Daily wallet')),
          body: const PhysicalBackupInstructions(
            lastTestTimestamp: 'yesterday',
            sealedContent: ExcludeSemantics(child: Text('Sealed slot')),
          ),
          showNext: true,
          onNext: () => next++,
        ),
      );
      expect(find.text('Sealed slot'), findsOneWidget);
      expect(find.bySemanticsLabel('Sealed slot'), findsNothing);
      expect(
        find.bySemanticsLabel(
          backups(
            tester,
            PhysicalBackupPage,
          ).testBackupLastBackupTest('yesterday'),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.bySemanticsLabel(
          backups(tester, PhysicalBackupPage).testBackupNext,
        ),
      );
      expect(next, 1);
      await checkTargets(tester);
    },
  );

  _semanticsTest('encrypted vault hub exposes all four vault actions', (
    tester,
  ) async {
    final actions = <String>[];
    await pump(
      tester,
      EncryptedVaultPage(
        status: BackupPageStatus.notTested,
        onBack: () => actions.add('back'),
        onStartBackup: () => actions.add('create'),
        onTest: () => actions.add('test'),
        onViewVaultKey: () => actions.add('key'),
        onOpenSettings: () => actions.add('server'),
      ),
    );
    final copy = backups(tester, EncryptedVaultPage);
    final rowYs = [
      tester.getCenter(find.text(copy.encryptedVaultCreateButton)).dy,
      tester.getCenter(find.text(copy.encryptedVaultTestButton)).dy,
      tester.getCenter(find.text(copy.encryptedVaultShowKeyButton)).dy,
      tester.getCenter(find.text(copy.encryptedVaultKeyServerButton)).dy,
    ];
    expect(rowYs, orderedEquals([...rowYs]..sort()));
    await tester.tap(find.bySemanticsLabel(copy.encryptedVaultCreateButton));
    await tester.tap(find.bySemanticsLabel(copy.encryptedVaultTestButton));
    await tester.tap(find.bySemanticsLabel(copy.encryptedVaultShowKeyButton));
    await tester.tap(find.bySemanticsLabel(copy.encryptedVaultKeyServerButton));
    await tester.tap(find.byTooltip('Back'));
    expect(actions, ['create', 'test', 'key', 'server', 'back']);
    await checkTargets(tester);
  });

  Color? statusDotColor(WidgetTester tester) {
    final box = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byType(BullStatusDot),
        matching: find.byType(DecoratedBox),
      ),
    );
    return switch (box.decoration) {
      BoxDecoration(:final color) => color,
      _ => null,
    };
  }

  for (final themeType in AppThemeType.values) {
    testWidgets(
      'backup settings colors Tested, Not tested, Unknown and default statuses in $themeType',
      (tester) async {
        final theme = AppTheme.themeData(themeType);
        await pump(
          tester,
          BackupSettingsPage(
            phrase: (status: BackupPageStatus.tested, onOpen: () {}),
            vault: (status: BackupPageStatus.notTested, onOpen: () {}),
            onBack: () {},
            onLabels: () {},
            onTransactions: () {},
            metadata: SettingsListRow(
              icon: Icons.cloud_sync_outlined,
              title: 'Metadata',
              status: 'On',
              onTap: () {},
            ),
          ),
          theme: theme,
        );

        final colors = tester.element(find.byType(BackupSettingsPage)).bull;
        final copy = backups(tester, BackupSettingsPage);
        expect(
          tester
              .widget<Text>(find.text(copy.backupSettingsTested))
              .style
              ?.color,
          colors.success,
        );
        expect(
          tester
              .widget<Text>(find.text(copy.backupSettingsNotTested))
              .style
              ?.color,
          colors.error,
        );
        expect(tester.widget<Text>(find.text('On')).style?.color, colors.text);

        await pump(
          tester,
          BackupSettingsPage(
            phrase: (status: BackupPageStatus.notTested, onOpen: () {}),
            vault: (status: BackupPageStatus.unknown, onOpen: () {}),
            onBack: () {},
            onLabels: () {},
            onTransactions: () {},
          ),
          theme: theme,
        );

        expect(
          tester
              .widget<Text>(find.text(copy.backupSettingsNotTested))
              .style
              ?.color,
          colors.error,
        );
        expect(
          tester.widget<Text>(find.text(copy.coreScreensUnknown)).style?.color,
          colors.warning,
        );
        expect(colors.warning, isNot(colors.success));
        expect(colors.warning, isNot(colors.error));
      },
    );

    testWidgets(
      'encrypted vault colors status dot and text for Tested, Not tested and Unknown in $themeType',
      (tester) async {
        final theme = AppTheme.themeData(themeType);
        final cases = <(BackupPageStatus, Color Function(BullTheme))>[
          (BackupPageStatus.tested, (c) => c.success),
          (BackupPageStatus.notTested, (c) => c.error),
          (BackupPageStatus.unknown, (c) => c.warning),
        ];

        for (final (status, expectedColor) in cases) {
          await pump(
            tester,
            EncryptedVaultPage(
              status: status,
              onBack: () {},
              onStartBackup: () {},
              onOpenSettings: () {},
            ),
            theme: theme,
          );

          final colors = tester.element(find.byType(EncryptedVaultPage)).bull;
          final expected = expectedColor(colors);
          final label = status.label(backups(tester, EncryptedVaultPage));
          expect(statusDotColor(tester), expected, reason: label);
          expect(
            tester.widget<Text>(find.text(label)).style?.color,
            expected,
            reason: label,
          );
        }
      },
    );
  }
}
