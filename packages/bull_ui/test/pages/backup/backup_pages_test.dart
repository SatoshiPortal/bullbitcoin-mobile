import 'package:bull_ui/pages.dart';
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
  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: bullUiLocalizationsDelegates,
        theme: ThemeData(extensions: testBullExtensions),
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
          onOpen: () => actions.add('start'),
        ),
        vault: (
          label: 'Encrypted vault',
          status: 'Unknown',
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
}
