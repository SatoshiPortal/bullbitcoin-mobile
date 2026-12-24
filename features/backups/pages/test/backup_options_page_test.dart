import 'package:backups_pages/backups_pages.dart'
    show BackupsLocalizations, BackupOptionsPage, lookupBackupsLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final copy = lookupBackupsLocalizations(const Locale('en'));
  Widget app(Widget page) => MaterialApp(
    theme: ThemeData(
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    localizationsDelegates: [BackupsLocalizations.delegate],
    home: page,
  );

  BackupOptionsPage page({
    void Function()? onEncrypted,
    void Function()? onPhysical,
    void Function()? onBack,
    bool verify = false,
  }) => BackupOptionsPage(
    verify: verify,
    onEncrypted: onEncrypted ?? () {},
    onPhysical: onPhysical ?? () {},
    onBack: onBack ?? () {},
  );

  testWidgets('each option reports its own tap and the bar pops', (
    tester,
  ) async {
    final taps = <String>[];
    var backs = 0;
    await tester.pumpWidget(
      app(
        page(
          onEncrypted: () => taps.add('encrypted'),
          onPhysical: () => taps.add('physical'),
          onBack: () => backs++,
        ),
      ),
    );

    await tester.tap(find.text('Encrypted vault'));
    await tester.tap(find.text('Physical backup'));
    expect(taps, ['encrypted', 'physical']);

    await tester.tap(find.byTooltip('Back'));
    expect(backs, 1);
  });

  testWidgets('the help link opens the localized help sheet', (tester) async {
    await tester.pumpWidget(app(page()));

    await tester.tap(find.text(copy.backupWalletHowToDecide));
    await tester.pumpAndSettle();
    expect(
      find.text(copy.backupWalletHowToDecideBackupLosePhysical),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip(copy.closeDialogButton));
    await tester.pumpAndSettle();
    expect(
      find.text(copy.backupWalletHowToDecideBackupLosePhysical),
      findsNothing,
    );
  });

  testWidgets('the verify route uses its localized title and keeps help', (
    tester,
  ) async {
    await tester.pumpWidget(app(page(verify: true)));
    expect(find.text(copy.testBackupTitle.toUpperCase()), findsOneWidget);
    expect(find.text(copy.backupWalletHowToDecide), findsOneWidget);
  });

  // AGENTS.md "Accessibility": a card is one named button, not a title plus a
  // description the reader has to stitch together.
  testWidgets('each card is a single named button', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(app(page()));

    for (final (title, description, tag) in [
      (
        copy.backupWalletEncryptedVaultTitle,
        copy.backupWalletEncryptedVaultDescription,
        copy.backupWalletEncryptedVaultTag,
      ),
      (
        copy.backupWalletPhysicalBackupTitle,
        copy.backupWalletPhysicalBackupDescription,
        copy.backupWalletPhysicalBackupTag,
      ),
    ]) {
      final buttons = find.bySemanticsLabel(RegExp(title));
      expect(buttons, findsOneWidget, reason: '$title names one node');
      final node = tester.getSemantics(buttons);
      final data = node.getSemanticsData();
      expect(data.label, [title, description, tag].join('\n'));
      expect(data.tooltip, isEmpty);
      expect(node, isSemantics(isButton: true, hasTapAction: true));
    }

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    handle.dispose();
  });
}
