import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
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
    ImportHomePage page({required bool showHardware}) => ImportHomePage(
      genericActions: [
        (option: ImportHomeOption.mnemonic, onTap: () => opened = 'mnemonic'),
        (
          option: ImportHomeOption.watchOnly,
          onTap: () => opened = 'watch-only',
        ),
      ],
      hardwareActions: [
        if (showHardware)
          (
            option: ImportHomeOption.coldcardQ,
            onTap: () => opened = 'coldcard',
          ),
      ],
    );
    await pumpPage(tester, page(showHardware: true));
    expect(find.text('Add a new wallet'), findsOneWidget);
    expect(find.text('Hardware wallets'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Hardware wallets')),
      matchesSemantics(label: 'Hardware wallets', isHeader: true),
    );
    await tester.tap(find.bySemanticsLabel('Coldcard Q'));
    expect(opened, 'coldcard');
    await expectTargets(tester);

    await pumpPage(tester, page(showHardware: false));
    expect(find.text('Hardware wallets'), findsNothing);
    expect(find.text('Coldcard Q'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Import watch-only'));
    expect(opened, 'watch-only');
  });

  testPage(
    'hardware instructions show the warning and camera action when supplied',
    (tester) async {
      var scans = 0;
      ImportHardwarePage page({required bool hasCamera}) => ImportHardwarePage(
        title: hasCamera ? 'Connect Blockstream Jade' : 'Connect Coldcard Mk4',
        description: hasCamera
            ? 'Scan the QR code from your Blockstream Jade'
            : 'Import the wallet descriptor from your Coldcard Mk4',
        // This test verifies the page layout, not the image decoder or bundle.
        illustration: const AssetImage(
          'assets/bull_exchange_mark.png',
          package: 'bull_ui',
        ),
        layoutSize: const Size(390, 844),
        warning: hasCamera ? 'Update Jade to the latest firmware' : null,
        actions: [
          if (hasCamera) (label: 'Open the camera', onPressed: () => scans++),
          if (!hasCamera) (label: 'Scan NFC', onPressed: () => scans++),
          (label: 'Instructions', onPressed: () {}),
        ],
      );
      await pumpPage(tester, page(hasCamera: true));
      expect(find.text('Connect Blockstream Jade'), findsOneWidget);
      expect(find.text('Update Jade to the latest firmware'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Open the camera'));
      expect(scans, 1);
      await expectTargets(tester);

      await pumpPage(tester, page(hasCamera: false));
      expect(find.text('Connect Coldcard Mk4'), findsOneWidget);
      expect(find.text('Update Jade to the latest firmware'), findsNothing);
      expect(find.bySemanticsLabel('Open the camera'), findsNothing);
      expect(find.bySemanticsLabel('Scan NFC'), findsOneWidget);
    },
  );

  testPage('mnemonic arranges its caller-owned entry and loading state', (
    tester,
  ) async {
    var back = 0;
    ImportMnemonicPage page({required bool isLoading}) => ImportMnemonicPage(
      title: 'Import Mnemonic',
      isLoading: isLoading,
      onBack: () => back++,
      entry: const Center(child: Text('Empty recovery phrase form')),
    );
    await pumpPage(tester, page(isLoading: false));
    expect(find.bySemanticsLabel('Import Mnemonic'), findsOneWidget);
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
        onBack: () {},
        onContinue: null,
        scripts: [
          (
            type: ScriptType.bip84,
            balance: (satoshis: BigInt.from(125000), transactions: 3),
            issue: null,
            isLoading: false,
            isSelected: true,
            onSelect: () => selected = true,
            onRetry: null,
          ),
          (
            type: ScriptType.bip44,
            balance: null,
            issue: ImportScriptScanIssue.unsupported,
            isLoading: false,
            isSelected: false,
            onSelect: () {},
            onRetry: () => retried = true,
          ),
        ],
      ),
    );
    expect(find.text('Balance: 125000'), findsOneWidget);
    expect(
      find.text(
        'This wallet type is not supported on the selected Bitcoin network.',
      ),
      findsOneWidget,
    );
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

  testPage('watch-only switches between acquisition and supplied details', (
    tester,
  ) async {
    var scans = 0;
    ImportWatchOnlyPage page({Widget? details, String? error}) =>
        ImportWatchOnlyPage(
          title: 'Import watch-only',
          pasteHint: 'Paste a descriptor',
          scanLabel: 'Scan QR',
          input: '',
          details: details,
          error: error,
          onBack: () {},
          onScan: () => scans++,
          onPaste: (_) {},
        );
    await pumpPage(tester, page(error: 'Unsupported format'));
    expect(find.text('Paste a descriptor'), findsOneWidget);
    expect(find.byTooltip('Paste'), findsOneWidget);
    expect(find.text('Unsupported format'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Scan QR'));
    expect(scans, 1);
    await expectTargets(tester);
    await pumpPage(tester, page(details: const Text('Review sample wallet')));
    expect(find.text('Review sample wallet'), findsOneWidget);
    expect(find.bySemanticsLabel('Scan QR'), findsNothing);
  });

  testPage('scanner names close and exposes copy only after a scan', (
    tester,
  ) async {
    var closed = false;
    var copied = false;
    ScanWatchOnlyPage page({String? label}) => ScanWatchOnlyPage(
      closeIcon: Icons.cancel_outlined,
      scanner: const Center(child: Text('Camera preview')),
      scannedLabel: label,
      onCopy: () => copied = true,
      onClose: () => closed = true,
    );
    await pumpPage(tester, page());
    expect(find.text('Camera preview'), findsOneWidget);
    expect(find.bySemanticsLabel('Demo QR data'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    expect(closed, isTrue);
    await expectTargets(tester);
    await pumpPage(tester, page(label: 'Demo QR data'));
    await tester.tap(find.bySemanticsLabel('Demo QR data'));
    expect(copied, isTrue);
    await expectTargets(tester);
  });
}
