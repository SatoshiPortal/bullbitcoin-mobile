import 'package:bull_ui/app_theme.dart';
import 'package:all_seed_view_pages/all_seed_view_pages.dart'
    show SeedViewerPage;
import 'package:backups_pages/backups_pages.dart'
    show BackupSettingsPage, EncryptedVaultPage, PhysicalBackupPage;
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
        localizationsDelegates: bullUiLocalizationsDelegates,
        theme: theme ?? ThemeData(extensions: testBullExtensions),
        home: page,
      ),
    );
  }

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
        title: 'Backup',
        moneySection: 'Money backup',
        dataSection: 'Data backup',
        phrase: (
          label: 'Recovery phrase',
          status: 'Tested',
          statusTone: BullStatusTone.success,
          onOpen: () => actions.add('start'),
        ),
        vault: (
          label: 'Encrypted vault',
          status: 'Unknown',
          statusTone: BullStatusTone.warning,
          onOpen: () => actions.add('vault'),
        ),
        testLabel: 'Test Backup',
        vaultKeyLabel: 'View Vault Key',
        labelsLabel: 'Labels',
        transactionsLabel: 'Transactions',
        onBack: () => actions.add('back'),
        onTest: () => actions.add('test'),
        onLabels: () => actions.add('labels'),
        onTransactions: () => actions.add('transactions'),
        historicalWarning: const Text('Historical backup'),
      ),
    );
    expect(
      find.bySemanticsLabel(RegExp(r'Recovery phrase\s+Tested')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'Encrypted vault\s+Unknown')),
      findsOneWidget,
    );
    expect(find.text('Historical backup'), findsOneWidget);
    expect(find.text('View Vault Key'), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Money backup')),
      matchesSemantics(isHeader: true, label: 'Money backup'),
    );
    await tester.tap(find.bySemanticsLabel('Test Backup'));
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
      SeedViewerPage(
        title: 'Seed Viewer',
        revealLabel: 'Show Seeds',
        onReveal: () => revealed = true,
        onBack: () {},
      ),
    );
    await tester.tap(find.bySemanticsLabel('Show Seeds'));
    expect(revealed, isTrue);
    expect(find.bySemanticsLabel('Show Seeds'), findsOneWidget);
    await checkTargets(tester);
  });

  _semanticsTest('an empty inventory never offers reveal', (tester) async {
    await pump(
      tester,
      const SeedViewerPage(
        title: 'Seed Viewer',
        emptyMessage: 'No seeds found.',
        revealLabel: 'Show Seeds',
      ),
    );
    expect(find.bySemanticsLabel('No seeds found.'), findsOneWidget);
    expect(find.bySemanticsLabel('Show Seeds'), findsNothing);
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
          body: PhysicalBackupPage.instructions(
            heading: 'Write down your recovery phrase',
            warning: 'Store it somewhere safe.',
            lastTest: 'Last backup test: yesterday',
            sealedContent: const ExcludeSemantics(child: Text('Sealed slot')),
          ),
          nextLabel: 'Next',
          onNext: () => next++,
        ),
      );
      expect(find.text('Sealed slot'), findsOneWidget);
      expect(find.bySemanticsLabel('Sealed slot'), findsNothing);
      expect(
        find.bySemanticsLabel('Last backup test: yesterday'),
        findsOneWidget,
      );
      await tester.tap(find.bySemanticsLabel('Next'));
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
        title: 'Encrypted vault',
        description: 'Anonymous backup with strong encryption.',
        status: 'Not tested',
        statusTone: BullStatusTone.error,
        startBackupLabel: 'Create Vault',
        testLabel: 'Test Vault',
        vaultKeyLabel: 'Show Vault Key',
        settingsLabel: 'Key Server',
        onBack: () => actions.add('back'),
        onStartBackup: () => actions.add('create'),
        onTest: () => actions.add('test'),
        onViewVaultKey: () => actions.add('key'),
        onOpenSettings: () => actions.add('server'),
      ),
    );
    final rowYs = [
      tester.getCenter(find.text('Create Vault')).dy,
      tester.getCenter(find.text('Test Vault')).dy,
      tester.getCenter(find.text('Show Vault Key')).dy,
      tester.getCenter(find.text('Key Server')).dy,
    ];
    expect(rowYs, orderedEquals([...rowYs]..sort()));
    await tester.tap(find.bySemanticsLabel('Create Vault'));
    await tester.tap(find.bySemanticsLabel('Test Vault'));
    await tester.tap(find.bySemanticsLabel('Show Vault Key'));
    await tester.tap(find.bySemanticsLabel('Key Server'));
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
            title: 'Backup',
            moneySection: 'Money backup',
            dataSection: 'Data backup',
            phrase: (
              label: 'Recovery phrase',
              status: 'Tested',
              statusTone: BullStatusTone.success,
              onOpen: () {},
            ),
            vault: (
              label: 'Encrypted vault',
              status: 'Not tested',
              statusTone: BullStatusTone.error,
              onOpen: () {},
            ),
            testLabel: 'Test Backup',
            vaultKeyLabel: 'View Vault Key',
            labelsLabel: 'Labels',
            transactionsLabel: 'Transactions',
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
        expect(
          tester.widget<Text>(find.text('Tested')).style?.color,
          colors.success,
        );
        expect(
          tester.widget<Text>(find.text('Not tested')).style?.color,
          colors.error,
        );
        expect(tester.widget<Text>(find.text('On')).style?.color, colors.text);

        await pump(
          tester,
          BackupSettingsPage(
            title: 'Backup',
            moneySection: 'Money backup',
            dataSection: 'Data backup',
            phrase: (
              label: 'Recovery phrase',
              status: 'Not tested',
              statusTone: BullStatusTone.error,
              onOpen: () {},
            ),
            vault: (
              label: 'Encrypted vault',
              status: 'Unknown',
              statusTone: BullStatusTone.warning,
              onOpen: () {},
            ),
            testLabel: 'Test Backup',
            vaultKeyLabel: 'View Vault Key',
            labelsLabel: 'Labels',
            transactionsLabel: 'Transactions',
            onBack: () {},
            onLabels: () {},
            onTransactions: () {},
          ),
          theme: theme,
        );

        expect(
          tester.widget<Text>(find.text('Not tested')).style?.color,
          colors.error,
        );
        expect(
          tester.widget<Text>(find.text('Unknown')).style?.color,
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
        final cases = <(String, BullStatusTone, Color Function(BullTheme))>[
          ('Tested', BullStatusTone.success, (c) => c.success),
          ('Not tested', BullStatusTone.error, (c) => c.error),
          ('Unknown', BullStatusTone.warning, (c) => c.warning),
        ];

        for (final (label, tone, expectedColor) in cases) {
          await pump(
            tester,
            EncryptedVaultPage(
              title: 'Encrypted vault',
              description: 'Anonymous backup with strong encryption.',
              status: label,
              statusTone: tone,
              startBackupLabel: 'Create Vault',
              settingsLabel: 'Key Server',
              onBack: () {},
              onStartBackup: () {},
              onOpenSettings: () {},
            ),
            theme: theme,
          );

          final colors = tester.element(find.byType(EncryptedVaultPage)).bull;
          final expected = expectedColor(colors);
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
