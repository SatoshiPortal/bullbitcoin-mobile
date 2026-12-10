import 'package:bull_pages/bull_pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app(Widget page) => MaterialApp(
    theme: ThemeData(
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    home: page,
  );

  BackupOptionsView page({
    void Function()? onEncrypted,
    void Function()? onPhysical,
    void Function()? onBack,
    Widget? help,
  }) => BackupOptionsView(
    title: 'Backup your wallet',
    importanceWarning: 'Without a backup you lose your funds.',
    encrypted: BackupOptionData(
      title: 'Encrypted vault',
      description: 'Stored off the device, for when this phone is gone.',
      tag: 'Recommended',
      icon: const Icon(Icons.lock_outline),
      onTap: onEncrypted ?? () {},
    ),
    physical: BackupOptionData(
      title: 'Physical backup',
      description: 'Words on paper, for when the vault is unreachable.',
      icon: const Icon(Icons.description_outlined),
      onTap: onPhysical ?? () {},
    ),
    helpLabel: 'How to decide',
    onBack: onBack ?? () {},
    help: help,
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

  testWidgets('the help link opens the sheet it was given', (tester) async {
    await tester.pumpWidget(
      app(
        page(
          help: const BackupHelpSheet(
            copy: BackupHelpCopy(
              title: 'How to decide',
              closeLabel: 'Close',
              losePhysical: 'Without the paper, the vault alone must work.',
              encryptedVault: 'The vault needs your password and a server.',
              physicalRecommendation: 'Paper: ',
              physicalRecommendationText: 'keeps working offline.',
              encryptedRecommendation: 'Vault: ',
              encryptedRecommendationText: 'survives a lost phone.',
              moreInfo: 'Read the documentation for the full list.',
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('How to decide'));
    await tester.pumpAndSettle();
    expect(
      find.text('Without the paper, the vault alone must work.'),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(
      find.text('Without the paper, the vault alone must work.'),
      findsNothing,
    );
  });

  testWidgets('the help link is hidden without a sheet', (tester) async {
    await tester.pumpWidget(app(page()));
    expect(find.text('How to decide'), findsNothing);
  });

  // AGENTS.md "Accessibility": a card is one named button, not a title plus a
  // description the reader has to stitch together.
  testWidgets('each card is a single named button', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(app(page()));

    for (final (title, description, tag) in [
      (
        'Encrypted vault',
        'Stored off the device, for when this phone is gone.',
        'Recommended',
      ),
      (
        'Physical backup',
        'Words on paper, for when the vault is unreachable.',
        null,
      ),
    ]) {
      final buttons = find.bySemanticsLabel(RegExp(title));
      expect(buttons, findsOneWidget, reason: '$title names one node');
      final node = tester.getSemantics(buttons);
      final data = node.getSemanticsData();
      expect(data.label, [title, description, ?tag].join('\n'));
      expect(data.tooltip, isEmpty);
      expect(node, isSemantics(isButton: true, hasTapAction: true));
    }

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    handle.dispose();
  });
}
