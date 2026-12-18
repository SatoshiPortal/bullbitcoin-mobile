import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: bullUiLocalizationsDelegates,
      theme: ThemeData(extensions: testBullExtensions),
      home: page,
    ),
  );
}

void _testSemantics(
  String description,
  Future<void> Function(WidgetTester) body,
) {
  testWidgets(description, (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await body(tester);
    } finally {
      semantics.dispose();
    }
  });
}

void main() {
  _testSemantics('coin rows show their resolved confirmation status', (
    tester,
  ) async {
    var backs = 0;
    await _pump(
      tester,
      SpCoinsPage(
        title: 'Coins',
        emptyLabel: 'No coins yet',
        coins: const [
          (
            amount: '42,000 sats',
            subtitle: 'Demo outpoint · Block 900001',
            badge: Text('SP'),
            statusIcon: Icons.check_circle,
            statusColor: Colors.green,
            statusLabel: 'Unspent',
          ),
        ],
        onBack: () => backs++,
      ),
    );
    expect(find.text('42,000 sats'), findsOneWidget);
    expect(find.byTooltip('Unspent'), findsOneWidget);
    expect(find.text('No coins yet'), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    expect(backs, 1);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  _testSemantics('invalid chain shows advice instead of stale progress', (
    tester,
  ) async {
    await _pump(
      tester,
      const SpHeaderValidationPage(
        title: 'Header validation',
        status: 'Invalid chain',
        failed: true,
        progress: null,
        progressLabel: 'Block 9 / 10',
        percentLabel: '90%',
        invalidChainDetail: 'Switch to another server',
      ),
    );
    expect(find.text('Switch to another server'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('90%'), findsNothing);
  });

  _testSemantics(
    'receive displays a fake reusable QR, then requests generation in Taproot',
    (tester) async {
      var generated = 0;
      await _pump(
        tester,
        SpReceivePage(
          copy: const (
            title: 'Receive',
            reusableTab: 'Silent Payment',
            taprootTab: 'Taproot',
            reusableStatus: 'Manual scan required',
            reusableInfo: 'This address is reusable.',
            reusableUnavailable: 'Address unavailable',
            taprootInfo: 'Standard Bitcoin address',
            taprootEmpty: 'Tap below to generate a fresh address',
            generate: 'Generate address',
            generateNew: 'Generate new address',
            qrLabel: 'QR Code',
            addressTitle: 'Address',
            viewLabel: 'View address',
            copyLabel: 'Copy',
            copiedMessage: 'Copied to clipboard',
          ),
          reusableAddress: 'sp1qdemo-page-test-invalid',
          taprootAddress: '',
          isLoading: false,
          onGenerate: () => generated++,
        ),
      );
      expect(
        tester.widget<BullQrCode>(find.byType(BullQrCode)).data,
        'sp1qdemo-page-test-invalid',
      );
      expect(find.bySemanticsLabel('QR Code'), findsOneWidget);
      await tester.tap(find.text('Taproot'));
      await tester.pumpAndSettle();
      final generate = find.bySemanticsLabel('Generate address');
      expect(
        tester.getSemantics(generate),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: true),
      );
      await tester.tap(generate);
      expect(generated, 1);
    },
  );

  _testSemantics('scan ruler updates the height sent to the existing action', (
    tester,
  ) async {
    int? height;
    await _pump(
      tester,
      SpScanPage(
        title: 'Scan',
        autoScan: (isEnabled: false, label: 'Automatic scanning is off'),
        content: SpScanStartSection(
          minBirthday: 899000,
          tip: 900000,
          ticks: const [(height: 899500, label: 'Demo stop')],
          prompt: 'Choose where to start scanning',
          heightLabel: 'Block height',
          startLabel: (height) => 'Start scan from $height',
          onStart: (selected) => height = selected,
        ),
      ),
    );
    expect(find.bySemanticsLabel('Start scan from 899000'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Demo stop'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Start scan from 899500'));
    expect(height, 899500);
  });

  _testSemantics(
    'settings shows navigation entries and disables an empty console clear',
    (tester) async {
      var opened = 0;
      await _pump(
        tester,
        SpSettingsPage(
          copy: const (
            title: 'Settings',
            backendTitle: 'Server settings',
            walletTitle: 'Wallet management',
            consoleTitle: 'Notifications',
            consoleEmpty: 'No notifications yet.',
            clearConsole: 'Clear',
          ),
          backendForm: const SizedBox.shrink(),
          walletEntries: [
            BullSettingsEntryItem(
              icon: Icons.toll,
              title: 'Coins',
              onTap: () => opened++,
            ),
          ],
          consoleLines: const [],
          onBack: () {},
        ),
      );
      expect(find.text('No notifications yet.'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Clear')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      await tester.tap(find.text('Coins'));
      expect(opened, 1);
    },
  );

  _testSemantics('setup exposes wallet history selection and busy progress', (
    tester,
  ) async {
    int? selected;
    await _pump(
      tester,
      SpSetupPage(
        title: 'Create Silent Payments Wallet',
        isBusy: true,
        form: SpScanStartOptions(
          label: 'Wallet history',
          options: const [
            (title: 'New wallet', subtitle: 'Start now'),
            (title: 'Import existing wallet', subtitle: 'Choose a block'),
          ],
          selected: 0,
          onChanged: (value) => selected = value,
        ),
      ),
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    final option = find.bySemanticsLabel(RegExp('Import existing wallet'));
    expect(
      tester.getSemantics(option),
      isSemantics(hasCheckedState: true, isChecked: false),
    );
    await tester.tap(option);
    expect(selected, 1);
  });

  _testSemantics(
    'transaction offers verification and close on their own controls',
    (tester) async {
      var validation = 0;
      var closed = 0;
      await _pump(
        tester,
        SpTransactionPage(
          title: 'Transaction',
          isIncoming: true,
          status: 'Verifying',
          isVerificationFailed: false,
          amount: '42,000 sats',
          rows: const [
            BullDetailsTableItem(label: 'Direction', displayValue: 'Received'),
          ],
          transactionIdLabel: 'Transaction ID',
          transactionId: const Text('Demo transaction'),
          onClose: () => closed++,
          onOpenValidation: () => validation++,
        ),
      );
      await tester.tap(find.bySemanticsLabel('Verifying'));
      await tester.tap(find.byTooltip('Close'));
      expect(validation, 1);
      expect(closed, 1);
    },
  );

  _testSemantics(
    'wallet detail dispatches its scan and named settings controls',
    (tester) async {
      var settings = 0;
      var scan = 0;
      var sent = 0;
      var received = 0;
      await _pump(
        tester,
        SpWalletDetailPage(
          copy: const (
            title: 'Silent Payment Wallet',
            settings: 'Wallet settings',
            receive: 'Receive',
            send: 'Send',
            empty: 'No activity',
            loading: 'Loading',
            pending: 'Pending',
            today: 'Today',
            yesterday: 'Yesterday',
          ),
          balance: const Text('42,000 sats'),
          isLoading: false,
          historyByDay: const {},
          scanStatus: 'Scan behind',
          onRefresh: () async {},
          onBack: () {},
          onSettings: () => settings++,
          onScan: () => scan++,
          onReceive: () => received++,
          onSend: () => sent++,
        ),
      );
      expect(find.text('No activity'), findsOneWidget);
      await tester.tap(find.byTooltip('Wallet settings'));
      await tester.tap(find.bySemanticsLabel('Scan behind'));
      await tester.tap(find.bySemanticsLabel('Receive'));
      await tester.tap(find.bySemanticsLabel('Send'));
      expect(settings, 1);
      expect(scan, 1);
      expect(received, 1);
      expect(sent, 1);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    },
  );
}
