import 'package:wallet_import_pages/wallet_import_pages.dart'
    show
        ImportHardwareAction,
        ImportHardwareDevice,
        ImportHardwareListOption,
        ImportHardwareListPage,
        ImportHardwarePage,
        ImportHomePage,
        ImportLocalizations,
        ImportMnemonicPage,
        ImportScriptScanIssue,
        ImportScriptTypePage,
        ImportWatchOnlyDetails,
        ImportWatchOnlyFact,
        ImportWatchOnlyIssue,
        ImportWatchOnlyPage,
        ScanWatchOnlyPage;
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullFadingLinearProgress,
        BullUiLocalizations,
        bullUiLocalizationsDelegates;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show ScriptType;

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
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ImportLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: page,
      ),
    );
  }

  Future<void> expectTargets(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  testPage('import home offers the three methods and hides hardware', (
    tester,
  ) async {
    final taps = <String>[];
    ImportHomePage page({required bool showHardware}) => ImportHomePage(
      onBack: () => taps.add('back'),
      onRecoveryPhrase: () => taps.add('phrase'),
      onHardware: showHardware ? () => taps.add('hardware') : null,
      onWatchOnly: () => taps.add('watch'),
    );
    await pumpPage(tester, page(showHardware: true));
    expect(find.text('ADD A NEW WALLET'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Add a new wallet')),
      matchesSemantics(label: 'Add a new wallet', isHeader: true),
    );
    await tester.tap(find.bySemanticsLabel('Recovery phrase'));
    await tester.tap(find.bySemanticsLabel('Hardware wallet'));
    await tester.tap(find.bySemanticsLabel('Watch-only'));
    await tester.tap(find.byTooltip('Back'));
    expect(taps, ['phrase', 'hardware', 'watch', 'back']);
    await expectTargets(tester);

    await pumpPage(tester, page(showHardware: false));
    expect(find.bySemanticsLabel('Hardware wallet'), findsNothing);
    expect(find.bySemanticsLabel('Recovery phrase'), findsOneWidget);
    expect(find.bySemanticsLabel('Watch-only'), findsOneWidget);
    await expectTargets(tester);
  });

  testPage('hardware list names and opens each device', (tester) async {
    String? opened;
    await pumpPage(
      tester,
      ImportHardwareListPage(
        onBack: () => opened = 'back',
        devices: [
          (
            device: ImportHardwareListOption.coldcardQ,
            onTap: () => opened = 'q',
          ),
          (
            device: ImportHardwareListOption.ledger,
            onTap: () => opened = 'ledger',
          ),
        ],
      ),
    );
    expect(
      find.text(
        'Your keys stay on the device. Bull watches the balance and '
        'prepares transactions for it to sign.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsLabel('Coldcard Q'));
    expect(opened, 'q');
    await tester.tap(find.bySemanticsLabel('Ledger'));
    expect(opened, 'ledger');
    await tester.tap(find.byTooltip('Back'));
    expect(opened, 'back');
    await expectTargets(tester);
  });

  testPage('hardware instructions show the warning, link and pinned actions', (
    tester,
  ) async {
    final taps = <String>[];
    ImportHardwarePage page({required bool isJade}) => ImportHardwarePage(
      device: isJade
          ? ImportHardwareDevice.jade
          : ImportHardwareDevice.coldcardQ,
      onBack: () => taps.add('back'),
      onInstructions: () => taps.add('instructions'),
      primary: (
        action: isJade ? ImportHardwareAction.camera : ImportHardwareAction.nfc,
        onPressed: () => taps.add('primary'),
      ),
      secondary: isJade
          ? null
          : (
              action: ImportHardwareAction.camera,
              onPressed: () => taps.add('secondary'),
            ),
    );
    await pumpPage(tester, page(isJade: true));
    expect(find.text('CONNECT BLOCKSTREAM JADE'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Connect Blockstream Jade')),
      matchesSemantics(label: 'Connect Blockstream Jade', isHeader: true),
    );
    expect(
      find.text('Make sure your Jade is updated to the latest firmware'),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsLabel('Instructions'));
    await tester.tap(find.bySemanticsLabel('Open the camera'));
    await tester.tap(find.byTooltip('Back'));
    expect(taps, ['instructions', 'primary', 'back']);
    await expectTargets(tester);

    taps.clear();
    await pumpPage(tester, page(isJade: false));
    expect(find.text('CONNECT COLDCARD Q'), findsOneWidget);
    expect(
      find.text('Make sure your Jade is updated to the latest firmware'),
      findsNothing,
    );
    await tester.tap(find.bySemanticsLabel('Scan NFC'));
    await tester.tap(find.bySemanticsLabel('Open the camera'));
    expect(taps, ['primary', 'secondary']);
    await expectTargets(tester);
  });

  testPage('mnemonic arranges its caller-owned entry and loading state', (
    tester,
  ) async {
    var back = 0;
    ImportMnemonicPage page({required bool isLoading}) => ImportMnemonicPage(
      isLoading: isLoading,
      onBack: () => back++,
      entry: const Center(child: Text('Empty recovery phrase form')),
    );
    await pumpPage(tester, page(isLoading: false));
    expect(find.bySemanticsLabel('Recovery phrase'), findsOneWidget);
    expect(find.text('Empty recovery phrase form'), findsOneWidget);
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

  testPage('script type selection exposes selected state and retry', (
    tester,
  ) async {
    String? event;
    await pumpPage(
      tester,
      ImportScriptTypePage(
        onBack: () => event = 'back',
        onContinue: () => event = 'continue',
        scripts: [
          (
            type: ScriptType.bip84,
            balance: (satoshis: BigInt.from(120000), transactions: 3),
            issue: null,
            isLoading: false,
            isSelected: true,
            onSelect: () => event = 'segwit',
            onRetry: null,
          ),
          (
            type: ScriptType.bip49,
            balance: null,
            issue: ImportScriptScanIssue.serverUnavailable,
            isLoading: false,
            isSelected: false,
            onSelect: () => event = 'nested',
            onRetry: () => event = 'retry',
          ),
        ],
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Segwit')),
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
    await tester.tap(find.bySemanticsLabel('Nested Segwit'));
    expect(event, 'nested');
    await tester.tap(find.bySemanticsLabel('Retry'));
    expect(event, 'retry');
    await tester.tap(find.bySemanticsLabel('Continue'));
    expect(event, 'continue');
    await expectTargets(tester);
  });

  testPage('watch-only shows paste, scan, clear, facts, warning and label', (
    tester,
  ) async {
    final taps = <String>[];
    String? typed;
    String? label;
    ImportWatchOnlyPage page({
      ImportWatchOnlyIssue? issue,
      ImportWatchOnlyDetails? details,
      bool clearable = true,
    }) => ImportWatchOnlyPage(
      input: details == null ? '' : 'zpub6sample',
      issue: issue,
      details: details,
      onBack: () {},
      onChanged: (value) => typed = value,
      onScan: () => taps.add('scan'),
      onPaste: () => taps.add('paste'),
      onClear: clearable ? () => taps.add('clear') : null,
      onSubmit: details == null ? null : () => taps.add('submit'),
    );
    await pumpPage(tester, page(issue: ImportWatchOnlyIssue.invalidFormat));
    expect(find.text('Paste xpub, ypub, zpub or descriptor'), findsOneWidget);
    expect(find.byTooltip('Scan QR'), findsNothing);
    expect(find.bySemanticsLabel('Paste'), findsOneWidget);
    expect(find.bySemanticsLabel('Scan'), findsOneWidget);
    expect(find.bySemanticsLabel('Clear'), findsNothing);
    expect(
      find.text(
        "This doesn't look like a valid public key or descriptor. "
        'Double-check what you pasted.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsLabel('Paste'));
    await tester.tap(find.bySemanticsLabel('Scan'));
    expect(taps, ['paste', 'scan']);
    await tester.enterText(find.byType(EditableText).first, 'xpub123');
    expect(typed, 'xpub123');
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
    expect(find.bySemanticsLabel('Paste'), findsOneWidget);
    expect(find.bySemanticsLabel('Scan'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Clear'));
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
    await tester.enterText(find.byType(EditableText).last, 'Cold storage');
    await tester.tap(find.bySemanticsLabel('Add wallet'));
    expect(taps, ['xpub', 'device', 'submit']);
    expect(label, 'Cold storage');
    await expectTargets(tester);

    // A key the flow supplied disables editing, clearing, pasting and scanning.
    taps.clear();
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
    expect(
      tester.widget<TextField>(find.byType(TextField).first).enabled,
      isFalse,
    );
    for (final action in ['Clear', 'Paste', 'Scan']) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(action)),
        isSemantics(
          label: action,
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
        ),
      );
      await tester.tap(find.bySemanticsLabel(action), warnIfMissed: false);
    }
    expect(taps, isEmpty);
    await expectTargets(tester);
  });

  testPage('scanner names the device and offers its instructions', (
    tester,
  ) async {
    final taps = <String>[];
    ScanWatchOnlyPage page({String? label, bool withDevice = true}) =>
        ScanWatchOnlyPage(
          device: withDevice ? ImportHardwareDevice.seedSigner : null,
          onInstructions: withDevice ? () => taps.add('instructions') : null,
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
    await pumpPage(tester, page(label: 'Demo QR data', withDevice: false));
    expect(find.bySemanticsLabel('Instructions'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Demo QR data'));
    expect(taps, ['copy']);
    await expectTargets(tester);
  });
}
