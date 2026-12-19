import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullFadingLinearProgress,
        BullUiLocalizations,
        bullUiLocalizationsDelegates;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  void testPage(String description, Future<void> Function(WidgetTester) body) {
    testWidgets(description, (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await body(tester);
      } finally {
        handle.dispose();
      }
    });
  }

  Future<void> pumpPage(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: bullUiLocalizationsDelegates,
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: page,
      ),
    );
  }

  Future<void> expectTargets(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  testPage('import home names and opens the available options', (tester) async {
    String? opened;
    var back = 0;
    ImportHomePage page({required bool showHardware}) => ImportHomePage(
      title: 'Add a wallet',
      recoveryPhraseTitle: 'Recovery phrase',
      hardwareTitle: 'Hardware wallet',
      watchOnlyTitle: 'Watch-only',
      onBack: () => back++,
      onRecoveryPhrase: () => opened = 'phrase',
      onHardware: showHardware ? () => opened = 'hardware' : null,
      onWatchOnly: () => opened = 'watch-only',
    );
    await pumpPage(tester, page(showHardware: true));
    expect(find.text('ADD A WALLET'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Add a wallet')),
      matchesSemantics(label: 'Add a wallet', isHeader: true),
    );
    await tester.tap(find.text('Recovery phrase'));
    expect(opened, 'phrase');
    await tester.tap(find.text('Hardware wallet'));
    expect(opened, 'hardware');
    await tester.tap(find.byTooltip('Back'));
    expect(back, 1);
    await expectTargets(tester);

    await pumpPage(tester, page(showHardware: false));
    expect(find.text('Hardware wallet'), findsNothing);
    await tester.tap(find.text('Watch-only'));
    expect(opened, 'watch-only');
  });

  testPage('hardware list explains the import and opens a device', (
    tester,
  ) async {
    String? opened;
    await pumpPage(
      tester,
      ImportHardwareListPage(
        title: 'Hardware wallet',
        description: 'Your keys stay on the device.',
        onBack: () {},
        devices: [
          (title: 'Coldcard Q', onTap: () => opened = 'coldcard'),
          (title: 'Ledger', onTap: () => opened = 'ledger'),
        ],
      ),
    );
    expect(find.bySemanticsLabel('Hardware wallet'), findsOneWidget);
    expect(find.text('Your keys stay on the device.'), findsOneWidget);
    await tester.tap(find.text('Ledger'));
    expect(opened, 'ledger');
    await expectTargets(tester);
  });

  testPage('hardware device shows its warning, instructions and scan actions', (
    tester,
  ) async {
    final taps = <String>[];
    ImportHardwarePage page({required bool coldcard}) => ImportHardwarePage(
      title: coldcard ? 'Coldcard Q' : 'Blockstream Jade',
      headline: coldcard ? 'Connect Coldcard Q' : 'Connect Blockstream Jade',
      description: coldcard
          ? 'Import the wallet descriptor from your Coldcard Q'
          : 'Scan the QR code from your Blockstream Jade',
      warning: coldcard ? null : 'Update Jade to the latest firmware',
      onBack: () {},
      instructionsLabel: 'Instructions',
      onInstructions: () => taps.add('instructions'),
      primary: coldcard
          ? (label: 'Scan NFC', icon: null, onPressed: () => taps.add('nfc'))
          : (
              label: 'Open the camera',
              icon: Icons.qr_code_scanner,
              onPressed: () => taps.add('camera'),
            ),
      secondary: coldcard
          ? (
              label: 'Open the camera',
              icon: Icons.qr_code_scanner,
              onPressed: () => taps.add('camera'),
            )
          : null,
    );
    await pumpPage(tester, page(coldcard: false));
    expect(find.bySemanticsLabel('Blockstream Jade'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Connect Blockstream Jade')),
      matchesSemantics(label: 'Connect Blockstream Jade', isHeader: true),
    );
    expect(find.text('Update Jade to the latest firmware'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Open the camera'));
    await tester.tap(find.bySemanticsLabel('Instructions'));
    expect(taps, ['camera', 'instructions']);
    expect(find.bySemanticsLabel('Scan NFC'), findsNothing);
    await expectTargets(tester);

    taps.clear();
    await pumpPage(tester, page(coldcard: true));
    expect(find.text('Update Jade to the latest firmware'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Scan NFC'));
    await tester.tap(find.bySemanticsLabel('Open the camera'));
    expect(taps, ['nfc', 'camera']);
    await expectTargets(tester);
  });

  testPage('mnemonic arranges its caller-owned entry and loading state', (
    tester,
  ) async {
    var back = 0;
    ImportMnemonicPage page({required bool isLoading}) => ImportMnemonicPage(
      title: 'Recovery phrase',
      isLoading: isLoading,
      onBack: () => back++,
      entry: const Center(child: Text('Empty recovery phrase form')),
    );
    await pumpPage(tester, page(isLoading: false));
    expect(find.bySemanticsLabel('Recovery phrase'), findsOneWidget);
    expect(find.text('Empty recovery phrase form'), findsOneWidget);
    expect(
      tester
          .widget<BullFadingLinearProgress>(
            find.byType(BullFadingLinearProgress),
          )
          .trigger,
      isFalse,
    );
    await tester.tap(find.byTooltip('Back'));
    expect(back, 1);
    await expectTargets(tester);

    await pumpPage(tester, page(isLoading: true));
    expect(
      tester
          .widget<BullFadingLinearProgress>(
            find.byType(BullFadingLinearProgress),
          )
          .trigger,
      isTrue,
    );
  });

  testPage('script type displays summaries, retry and disabled continue', (
    tester,
  ) async {
    var selected = false;
    var retried = false;
    await pumpPage(
      tester,
      ImportScriptTypePage(
        title: 'Import Mnemonic',
        description: 'Choose a wallet type',
        retryLabel: 'Retry',
        continueLabel: 'Continue',
        onBack: () {},
        onContinue: null,
        scripts: [
          (
            title: 'Segwit',
            summary: const ['Balance: 125000', 'Transactions: 3'],
            isLoading: false,
            isSelected: true,
            onSelect: () => selected = true,
            onRetry: null,
          ),
          (
            title: 'Legacy',
            summary: const ['Could not check balance'],
            isLoading: false,
            isSelected: false,
            onSelect: () {},
            onRetry: () => retried = true,
          ),
        ],
      ),
    );
    expect(find.text('Balance: 125000'), findsOneWidget);
    expect(find.text('Could not check balance'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Segwit')),
      matchesSemantics(
        label: 'Segwit',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.bySemanticsLabel('Retry'));
    expect(retried, isTrue);
    expect(selected, isFalse);
    await tester.tap(find.text('Segwit'));
    expect(selected, isTrue);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Continue')),
      matchesSemantics(
        label: 'Continue',
        isButton: true,
        hasEnabledState: true,
      ),
    );
    await expectTargets(tester);
  });

  testPage('watch-only asks for a key, then reviews what it read', (
    tester,
  ) async {
    final taps = <String>[];
    String? label;
    ImportWatchOnlyPage page({
      ImportWatchOnlyDetails? details,
      String? error,
      bool clearable = true,
    }) => ImportWatchOnlyPage(
      title: 'Watch-only',
      inputTitle: 'Public key or descriptor',
      pasteHint: 'Paste a descriptor',
      scanLabel: 'Scan QR',
      input: details == null ? '' : 'zpub6sample',
      details: details,
      error: error,
      submitLabel: 'Add wallet',
      onBack: () {},
      onScan: () => taps.add('scan'),
      onPaste: (_) {},
      onClear: clearable ? () => taps.add('clear') : null,
      onSubmit: details == null ? null : () => taps.add('submit'),
    );
    await pumpPage(tester, page(error: 'Unsupported format'));
    expect(find.text('Paste a descriptor'), findsOneWidget);
    expect(find.byTooltip('Paste'), findsOneWidget);
    expect(find.byTooltip('Clear text'), findsNothing);
    expect(find.text('Unsupported format'), findsOneWidget);
    await tester.tap(find.byTooltip('Scan QR'));
    expect(taps, ['scan']);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Add wallet')),
      matchesSemantics(
        label: 'Add wallet',
        isButton: true,
        hasEnabledState: true,
      ),
    );
    await expectTargets(tester);

    taps.clear();
    await pumpPage(
      tester,
      page(
        details: ImportWatchOnlyDetails(
          facts: [
            ImportWatchOnlyFact(
              caption: 'Key type',
              value: 'zpub',
              badge: 'Valid',
              trailing: (caption: 'Network', value: 'Mainnet'),
              link: (label: 'Show as xpub', onTap: () => taps.add('xpub')),
            ),
            ImportWatchOnlyFact(
              caption: 'Signing device',
              value: 'Unknown',
              onTap: () => taps.add('device'),
            ),
          ],
          warningTitle: 'Derivation Path Warning',
          warning: 'Check the first address.',
          labelTitle: 'Label',
          labelHint: 'Required',
          label: '',
          onLabelChanged: (value) => label = value,
        ),
      ),
    );
    expect(find.text('zpub6sample'), findsOneWidget);
    expect(find.byTooltip('Paste'), findsNothing);
    await tester.tap(find.byTooltip('Clear text'));
    expect(taps, ['clear']);
    taps.clear();
    expect(find.text('VALID'), findsOneWidget);
    expect(find.text('Mainnet'), findsOneWidget);
    expect(find.text('Check the first address.'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Signing device')),
      matchesSemantics(
        label: 'Signing device',
        value: 'Unknown',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.bySemanticsLabel('Show as xpub'));
    await tester.tap(find.bySemanticsLabel('Signing device'));
    await tester.enterText(find.byType(EditableText), 'Cold storage');
    await tester.tap(find.bySemanticsLabel('Add wallet'));
    expect(taps, ['xpub', 'device', 'submit']);
    expect(label, 'Cold storage');
    await expectTargets(tester);

    // A key the flow supplied offers neither clear nor paste.
    await pumpPage(
      tester,
      page(
        clearable: false,
        details: ImportWatchOnlyDetails(
          facts: const [],
          warningTitle: 'Derivation Path Warning',
          labelTitle: 'Label',
          labelHint: 'Required',
          label: '',
          onLabelChanged: (_) {},
        ),
      ),
    );
    expect(find.text('zpub6sample'), findsOneWidget);
    expect(find.byTooltip('Clear text'), findsNothing);
    expect(find.byTooltip('Paste'), findsNothing);
  });

  testPage('scanner names the device and offers its instructions', (
    tester,
  ) async {
    final taps = <String>[];
    ScanWatchOnlyPage page({String? label, bool device = true}) =>
        ScanWatchOnlyPage(
          title: device ? 'SeedSigner' : 'Scan QR',
          prompt: device ? 'Scan the QR code from your SeedSigner' : null,
          instructionsLabel: device ? 'Instructions' : null,
          onInstructions: device ? () => taps.add('instructions') : null,
          scanner: const Center(child: Text('Camera preview')),
          scannedLabel: label,
          onCopy: () => taps.add('copy'),
          onBack: () => taps.add('back'),
        );
    await pumpPage(tester, page());
    expect(find.text('Camera preview'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('SeedSigner')),
      matchesSemantics(label: 'SeedSigner', isHeader: true),
    );
    expect(find.text('Scan the QR code from your SeedSigner'), findsOneWidget);
    expect(find.bySemanticsLabel('Demo QR data'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Instructions'));
    await tester.tap(find.byTooltip('Back'));
    expect(taps, ['instructions', 'back']);
    await expectTargets(tester);

    taps.clear();
    await pumpPage(tester, page(label: 'Demo QR data', device: false));
    expect(find.bySemanticsLabel('Instructions'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Demo QR data'));
    expect(taps, ['copy']);
    await expectTargets(tester);
  });
}
