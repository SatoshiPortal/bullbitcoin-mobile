import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Builder, Icons, MaterialLocalizations;

import 'signer_test_app.dart';

void main() {
  testWidgets('Ledger initial actions and wallet type have accessible names', (
    tester,
  ) async {
    var starts = 0;
    var backs = 0;
    var picks = 0;
    await mountSigner(
      tester,
      LedgerActionPage(
        copy: const SignerActionCopy(
          title: 'Import Ledger Wallet',
          headline: 'Connect Your Ledger Device',
          detail: 'Unlock your Ledger and open the Bitcoin app.',
        ),
        initial: true,
        discovering: false,
        icon: Icons.bluetooth,
        onBack: () => backs++,
        primary: (label: 'Start Import', onPressed: () => starts++),
        walletType: (
          label: 'Wallet Type:',
          value: 'Segwit (BIP84)',
          onPressed: () => picks++,
        ),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Connect Your Ledger Device')),
      matchesSemantics(
        label: 'Connect Your Ledger Device',
        isHeader: true,
        isLiveRegion: true,
      ),
    );
    final walletType = find.bySemanticsLabel('Wallet Type:');
    expect(
      tester.getSemantics(walletType),
      matchesSemantics(
        label: 'Wallet Type:',
        value: 'Segwit (BIP84)',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    await expectSignerTapTargets(tester);
    await tester.tap(walletType);
    await tester.tap(find.bySemanticsLabel('Start Import'));
    await tester.tap(find.byTooltip('Back'));
    expect((starts, backs, picks), (1, 1, 1));
  });

  for (final (headline, icon, discovering) in [
    ('Scanning for Devices', Icons.bluetooth_searching, true),
    ('Connecting to Nano X', Icons.bluetooth_searching, true),
    ('Showing address on Ledger…', Icons.verified_user, false),
    ('Address verified', Icons.check_circle, false),
    ('Verification failed', Icons.error, false),
  ]) {
    testWidgets('Ledger renders $headline', (tester) async {
      final operation = icon == Icons.verified_user;
      final error = icon == Icons.error;
      await mountSigner(
        tester,
        LedgerActionPage(
          copy: SignerActionCopy(
            title: 'Verify Address on Ledger',
            headline: headline,
            detail: 'Fixture detail',
          ),
          initial: false,
          discovering: discovering,
          icon: icon,
          address: operation
              ? (label: 'Address to verify:', value: 'abcde')
              : null,
          primary: error ? (label: 'Try Again', onPressed: () {}) : null,
        ),
      );
      expect(find.text(headline), findsOneWidget);
      expect(find.byIcon(icon), findsOneWidget);
      expect(
        tester
            .widget<BullFadingLinearProgress>(
              find.byType(BullFadingLinearProgress),
            )
            .trigger,
        discovering,
      );
      expect(find.text('abcd e'), operation ? findsOneWidget : findsNothing);
      expect(find.byTooltip('Back'), findsNothing);
      expect(find.bySemanticsLabel('Verify Address'), findsNothing);
      expect(
        find.bySemanticsLabel('Try Again'),
        error ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('Ledger help closes with its localized 48 dp tooltip', (
    tester,
  ) async {
    await mountSigner(
      tester,
      Builder(
        builder: (context) => LedgerActionPage(
          copy: const SignerActionCopy(
            title: 'Importer Ledger',
            headline: 'Connecter un Ledger',
            detail: 'Déverrouillez votre appareil.',
          ),
          initial: true,
          discovering: false,
          icon: Icons.bluetooth,
          help: (
            label: 'Besoin d’aide ?',
            onPressed: () => BullInstructionsSheet.show(
              context,
              title: 'Aide Ledger',
              instructions: const ['Redémarrez votre appareil.'],
              closeTooltip: MaterialLocalizations.of(context)
                  .closeButtonTooltip,
            ),
          ),
        ),
      ),
      locale: const Locale('fr'),
    );
    await tester.tap(find.bySemanticsLabel('Besoin d’aide ?'));
    await tester.pumpAndSettle();
    final close = find.byTooltip('Fermer');
    expect(close, findsOneWidget);
    expect(tester.getSize(close).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(close).height, greaterThanOrEqualTo(48));
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.text('Aide Ledger'), findsNothing);
  });
}
