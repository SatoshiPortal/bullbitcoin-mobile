import 'dart:ui' show Tristate;

import 'package:bull_ui/bull_ui.dart';
import 'package:signers_pages/signers_pages.dart'
    show LedgerActionPage, SignerActionCopy, SignerActionStage;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Builder, MaterialLocalizations, ValueKey;

import 'signer_test_app.dart';

void main() {
  testWidgets('Ledger initial actions and wallet type have accessible names', (
    tester,
  ) async {
    var starts = 0;
    var backs = 0;
    String? picked;
    await mountSigner(
      tester,
      LedgerActionPage(
        copy: const SignerActionCopy(
          title: 'Import Ledger Wallet',
          headline: 'Connect Your Ledger Device',
          detail: 'Unlock your Ledger and open the Bitcoin app.',
        ),
        stage: SignerActionStage.idle,
        onBack: () => backs++,
        primary: (label: 'Start Import', onPressed: () => starts++),
        walletType: (
          label: 'Select Wallet Type',
          selected: 'bip84',
          onSelected: (value) => picked = value,
          options: const [
            (value: 'bip84', title: 'Segwit (BIP84)', subtitle: 'Recommended'),
            (value: 'bip44', title: 'Legacy (BIP44)', subtitle: 'Older format'),
          ],
        ),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Connect Your Ledger Device')),
      matchesSemantics(label: 'Connect Your Ledger Device', isHeader: true),
    );
    expect(find.byType(BullFadingLinearProgress), findsNothing);
    final segwit = tester
        .getSemantics(find.byKey(const ValueKey('Segwit (BIP84)')))
        .getSemanticsData();
    final legacy = tester
        .getSemantics(find.byKey(const ValueKey('Legacy (BIP44)')))
        .getSemanticsData();
    expect(segwit.flagsCollection.isSelected, Tristate.isTrue);
    expect(legacy.flagsCollection.isSelected, Tristate.isFalse);
    await expectSignerTapTargets(tester);
    await tester.tap(find.byKey(const ValueKey('Legacy (BIP44)')));
    await tester.tap(find.bySemanticsLabel('Start Import'));
    await tester.tap(find.byTooltip('Back'));
    expect((starts, backs, picked), (1, 1, 'bip44'));
  });

  for (final (status, stage) in [
    ('Scanning for Devices', SignerActionStage.busy),
    ('Connecting to Nano X', SignerActionStage.busy),
    ('Showing address on Ledger…', SignerActionStage.busy),
    ('Address verified', SignerActionStage.success),
    ('Verification failed', SignerActionStage.failure),
  ]) {
    testWidgets('Ledger renders $status', (tester) async {
      final operation = status == 'Showing address on Ledger…';
      final error = stage == SignerActionStage.failure;
      await mountSigner(
        tester,
        LedgerActionPage(
          copy: const SignerActionCopy(
            title: 'Verify Address on Ledger',
            headline: 'Connect Your Ledger Device',
            detail: 'Unlock your Ledger and open the Bitcoin app.',
          ),
          status: (title: status, detail: 'Fixture detail'),
          stage: stage,
          address: operation
              ? (label: 'Address to verify:', value: 'abcde')
              : null,
          primary: error ? (label: 'Try Again', onPressed: () {}) : null,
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
          stage: SignerActionStage.idle,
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

  testWidgets('a Bluetooth notice replaces the status row', (tester) async {
    await mountSigner(
      tester,
      const LedgerActionPage(
        copy: SignerActionCopy(
          title: 'Import Ledger Wallet',
          headline: 'Connect Your Ledger Device',
          detail: 'Unlock your Ledger and open the Bitcoin app.',
        ),
        stage: SignerActionStage.failure,
        notice: 'Bluetooth permissions are required.',
      ),
    );
    expect(find.text('Bluetooth permissions are required.'), findsOneWidget);
    expect(find.byType(BullNotice), findsOneWidget);
    expect(find.byType(BullFadingLinearProgress), findsNothing);
  });
}
