import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('named recovery options and Back dispatch their own actions', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final taps = <String>[];
    await tester.pumpWidget(
      wrapWithTheme(
        OnboardingRecoverOptionsPage(
          title: 'Recover your wallet',
          encryptedBackupTitle: 'Encrypted vault',
          encryptedBackupDescription: 'Recover from the cloud',
          encryptedBackupIcon: const Icon(Icons.lock_outline),
          physicalBackupTitle: 'Physical backup',
          physicalBackupDescription: 'Recover from paper',
          physicalBackupIcon: const Icon(Icons.description_outlined),
          onBack: () => taps.add('back'),
          onEncryptedBackup: () => taps.add('vault'),
          onPhysicalBackup: () => taps.add('physical'),
        ),
      ),
    );

    for (final label in [
      'Encrypted vault\nRecover from the cloud',
      'Physical backup\nRecover from paper',
    ]) {
      final card = find.bySemanticsLabel(label);
      expect(
        tester.getSemantics(card),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
      await tester.tap(card);
    }
    await tester.tap(find.byTooltip('Back'));
    expect(taps, ['vault', 'physical', 'back']);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    semantics.dispose();
  });
}
