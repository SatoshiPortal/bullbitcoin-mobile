import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import 'signer_test_app.dart';

void main() {
  testWidgets('BitBox initial actions are named and reachable', (tester) async {
    var starts = 0;
    var helps = 0;
    await mountSigner(
      tester,
      BitBoxActionView(
        copy: const SignerActionCopy(
          title: 'Sign Transaction',
          headline: 'Connect Your BitBox Device',
          detail: 'Unlock your BitBox and connect it via USB.',
        ),
        icon: Icons.usb,
        onBack: () {},
        primary: (label: 'Start Signing', onPressed: () => starts++),
        help: (label: 'Need Help?', onPressed: () => helps++),
      ),
    );
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Connect Your BitBox Device')),
      matchesSemantics(
        label: 'Connect Your BitBox Device',
        isHeader: true,
        isLiveRegion: true,
      ),
    );
    await expectSignerTapTargets(tester);
    await tester.tap(find.bySemanticsLabel('Start Signing'));
    await tester.tap(find.bySemanticsLabel('Need Help?'));
    expect((starts, helps), (1, 1));
  });

  for (final (headline, icon) in [
    ('Scanning for Devices', Icons.search),
    ('Connecting to BitBox', Icons.link),
    ('Signing Transaction', Icons.sync),
    ('Waiting for password', Icons.lock),
    ('Pairing Code', Icons.security),
    ('Verify Address', Icons.verified_user),
    ('Transaction Signed Successfully', Icons.check_circle),
    ('Sign Transaction Failed', Icons.error),
  ]) {
    testWidgets('BitBox renders $headline', (tester) async {
      final address = icon == Icons.verified_user;
      final pairing = icon == Icons.security;
      final error = icon == Icons.error;
      var managesPermissions = 0;
      await mountSigner(
        tester,
        BitBoxActionView(
          copy: SignerActionCopy(
            title: 'Sign Transaction',
            headline: headline,
            detail: 'Fixture detail',
          ),
          icon: icon,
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
      expect(find.text(headline), findsOneWidget);
      expect(find.byIcon(icon), findsOneWidget);
      expect(find.text('abcd e'), address ? findsOneWidget : findsNothing);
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
