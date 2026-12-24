import 'package:bull_ui/bull_ui.dart' show BullFadingLinearProgress;
import 'package:signers_pages/signers_pages.dart'
    show BitBoxActionPage, SignerActionCopy, SignerActionStage;
import 'package:flutter_test/flutter_test.dart';

import 'signer_test_app.dart';

void main() {
  testWidgets('BitBox initial actions are named and reachable', (tester) async {
    var starts = 0;
    var helps = 0;
    await mountSigner(
      tester,
      BitBoxActionPage(
        copy: const SignerActionCopy(
          title: 'Sign Transaction',
          headline: 'Connect Your BitBox Device',
          detail: 'Unlock your BitBox and connect it via USB.',
        ),
        stage: SignerActionStage.idle,
        onBack: () {},
        primary: (label: 'Start Signing', onPressed: () => starts++),
        help: (label: 'Need Help?', onPressed: () => helps++),
      ),
    );
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Connect Your BitBox Device')),
      matchesSemantics(label: 'Connect Your BitBox Device', isHeader: true),
    );
    await expectSignerTapTargets(tester);
    await tester.tap(find.bySemanticsLabel('Start Signing'));
    await tester.tap(find.bySemanticsLabel('Need Help?'));
    expect((starts, helps), (1, 1));
  });

  for (final (status, stage) in [
    ('Scanning for Devices', SignerActionStage.busy),
    ('Connecting to BitBox', SignerActionStage.busy),
    ('Signing Transaction', SignerActionStage.busy),
    ('Waiting for password', SignerActionStage.busy),
    ('Pairing Code', SignerActionStage.busy),
    ('Verify Address', SignerActionStage.busy),
    ('Transaction Signed Successfully', SignerActionStage.success),
    ('Sign Transaction Failed', SignerActionStage.failure),
  ]) {
    testWidgets('BitBox renders $status', (tester) async {
      final address = status == 'Verify Address';
      final pairing = status == 'Pairing Code';
      final error = stage == SignerActionStage.failure;
      var managesPermissions = 0;
      await mountSigner(
        tester,
        BitBoxActionPage(
          copy: const SignerActionCopy(
            title: 'Sign Transaction',
            headline: 'Connect Your BitBox Device',
            detail: 'Unlock your BitBox and connect it via USB.',
          ),
          status: (title: status, detail: 'Fixture detail'),
          stage: stage,
          address: address
              ? (
                  label: 'Address to verify:',
                  value: 'abcde',
                  instruction: 'Compare the device address.',
                )
              : null,
          pairingCode: pairing
              ? (value: 'DEMO 0000', instruction: 'Confirm on the device.')
              : null,
          primary: error ? (label: 'Try Again', onPressed: () {}) : null,
          permissions: error
              ? (
                  label: 'Manage App Permissions',
                  onPressed: () => managesPermissions++,
                )
              : null,
        ),
      );
      expect(
        tester.getSemantics(find.text(status)),
        matchesSemantics(label: status, isLiveRegion: true),
      );
      expect(find.text('Fixture detail'), findsOneWidget);
      expect(
        tester
            .widget<BullFadingLinearProgress>(
              find.byType(BullFadingLinearProgress),
            )
            .trigger,
        stage == SignerActionStage.busy,
      );
      expect(find.text('abcd e'), address ? findsOneWidget : findsNothing);
      expect(
        find.text('Compare the device address.'),
        address ? findsOneWidget : findsNothing,
      );
      expect(find.text('DEMO 0000'), pairing ? findsOneWidget : findsNothing);
      expect(find.byTooltip('Back'), findsNothing);
      expect(find.bySemanticsLabel('Start Signing'), findsNothing);
      expect(
        find.bySemanticsLabel('Try Again'),
        error ? findsOneWidget : findsNothing,
      );
      final permissions = find.bySemanticsLabel('Manage App Permissions');
      expect(permissions, error ? findsOneWidget : findsNothing);
      if (error) {
        await tester.tap(permissions);
        expect(managesPermissions, 1);
      }
    });
  }
}
