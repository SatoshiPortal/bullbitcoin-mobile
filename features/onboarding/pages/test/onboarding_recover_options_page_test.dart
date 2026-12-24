import 'package:bull_ui/bull_ui.dart';
import 'package:onboarding_pages/onboarding_pages.dart'
    show OnboardingRecoverOptionsPage;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget page(List<String> taps) => wrapWithTheme(
    OnboardingRecoverOptionsPage(
      title: 'Restore your wallet',
      encryptedBackupTitle: 'Encrypted vault',
      physicalBackupTitle: 'Recovery phrase',
      onBack: () => taps.add('back'),
      onEncryptedBackup: () => taps.add('vault'),
      onPhysicalBackup: () => taps.add('physical'),
    ),
  );

  testWidgets('the encrypted vault comes first, then the recovery phrase', (
    tester,
  ) async {
    await tester.pumpWidget(page([]));

    final rows = tester
        .widgetList<BullListRow>(
          find.descendant(
            of: find.byType(BullListGroup),
            matching: find.byType(BullListRow),
          ),
        )
        .map((row) => (row.title, row.density, row.onTap != null))
        .toList();
    expect(rows, [
      ('Encrypted vault', BullListRowDensity.tall, true),
      ('Recovery phrase', BullListRowDensity.tall, true),
    ]);
    expect(
      tester.getTopLeft(find.text('Encrypted vault')).dy,
      lessThan(tester.getTopLeft(find.text('Recovery phrase')).dy),
    );
    // The headline is the page title, shown uppercase; the rows carry no
    // subtitle and lead with an icon tile each.
    final title = tester.widget<Text>(find.text('RESTORE YOUR WALLET'));
    expect(title.style?.fontSize, testBullTypography.pageTitle.fontSize);
    expect(
      tester
          .widgetList<BullListRow>(find.byType(BullListRow))
          .map((row) => (row.subtitle, (row.leading! as BullIconBox).icon)),
      [(null, Icons.lock_outline), (null, Icons.edit_outlined)],
    );
  });

  testWidgets('named recovery options and Back dispatch their own actions', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final taps = <String>[];
    await tester.pumpWidget(page(taps));

    expect(
      tester.getSemantics(find.bySemanticsLabel('Restore your wallet')),
      isSemantics(label: 'Restore your wallet', isHeader: true),
    );
    for (final label in ['Encrypted vault', 'Recovery phrase']) {
      final row = find.bySemanticsLabel(label);
      expect(
        tester.getSemantics(row),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
      await tester.tap(row);
    }
    await tester.tap(find.byTooltip('Back'));
    expect(taps, ['vault', 'physical', 'back']);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    semantics.dispose();
  });
}
