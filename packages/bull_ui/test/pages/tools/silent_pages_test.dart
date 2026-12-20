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
    var taps = 0;
    await _pump(
      tester,
      SpCoinsPage(
        title: 'Coins',
        emptyLabel: 'No coins yet',
        coins: [
          (
            amount: '42,000 sats',
            subtitle: 'Demo outpoint · Block 900001',
            badge: const Text('SP'),
            statusIcon: Icons.check_circle,
            statusColor: Colors.green,
            statusLabel: 'Unspent',
            onTap: () => taps++,
            tapLabel: 'Inspect outpoint',
          ),
        ],
        onBack: () => backs++,
      ),
    );
    expect(find.text('42,000 sats'), findsOneWidget);
    expect(find.byTooltip('Unspent'), findsOneWidget);
    expect(find.text('No coins yet'), findsNothing);
    final rowAction = find.bySemanticsLabel(RegExp('Inspect outpoint'));
    expect(
      tester.getSemantics(rowAction),
      isSemantics(isButton: true, hasTapAction: true),
    );
    await tester.tap(find.text('Demo outpoint · Block 900001'));
    expect(taps, 1);
    await tester.tap(find.byTooltip('Back'));
    expect(backs, 1);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  _testSemantics('invalid chain warns and offers the server action', (
    tester,
  ) async {
    var opened = 0;
    await _pump(
      tester,
      SpHeaderValidationPage(
        title: 'Header validation',
        status: 'Invalid chain',
        tone: BullStatusTone.error,
        progress: null,
        progressLabel: 'Block 9 / 10',
        percentLabel: '90%',
        warning: (title: 'Wrong chain', body: 'Switch to another server'),
        actionLabel: 'Server settings',
        onAction: () => opened++,
      ),
    );
    expect(find.text('Switch to another server'), findsOneWidget);
    expect(find.text('90%'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Server settings'));
    expect(opened, 1);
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
            taprootHeadline: 'A standard address',
            taprootInfo: 'Standard Bitcoin address',
            generate: 'Generate address',
            generateNew: 'Generate new address',
            qrLabel: 'QR Code',
            shareLabel: 'Share',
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
      await tester.tap(
        find.bySemanticsLabel(RegExp('Taproot', caseSensitive: false)),
      );
      await tester.pumpAndSettle();
      expect(find.text('A standard address'), findsOneWidget);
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

  _testSemantics('settings rows dispatch and a disabled delete stays inert', (
    tester,
  ) async {
    final opened = <String>[];
    bool? autoScan;
    await _pump(
      tester,
      SpSettingsPage(
        copy: const (
          title: 'Silent Payments',
          serversTitle: 'Server settings',
          serversSubtitle: 'Blindbit and Electrum',
          minScanTitle: 'Minimum scan amount',
          autoScanTitle: 'Automatic scanning',
          scanTitle: 'Scan',
          headerValidationTitle: 'Header validation',
          clearTitle: 'Clear scan state',
          clearSubtitle: 'Keeps payments',
          consoleTitle: 'Notifications',
          deleteLabel: 'Delete wallet',
        ),
        minScanValue: '500 sats',
        autoScan: (
          subtitle: 'Off',
          enabled: false,
          onChanged: (value) => autoScan = value,
        ),
        headerValidation: (subtitle: 'Valid', tone: BullStatusTone.success),
        onBack: () {},
        onServers: () => opened.add('servers'),
        onMinScan: () => opened.add('min'),
        onScan: () => opened.add('scan'),
        onHeaderValidation: () => opened.add('headers'),
        onClear: () => opened.add('clear'),
        onConsole: () => opened.add('console'),
        onDelete: null,
      ),
    );
    expect(find.text('500 sats'), findsOneWidget);
    for (final label in [
      'Server settings',
      'Minimum scan amount',
      'Scan',
      'Header validation',
      'Clear scan state',
      'Notifications',
    ]) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
    }
    expect(opened, ['servers', 'min', 'scan', 'headers', 'clear', 'console']);
    await tester.tap(find.byType(BullSwitch));
    expect(autoScan, isTrue);
    await tester.ensureVisible(find.text('Delete wallet'));
    await tester.tap(find.text('Delete wallet'), warnIfMissed: false);
    expect(opened, hasLength(6));
  });

  _testSemantics('notifications sheet disables an empty clear', (tester) async {
    await _pump(
      tester,
      const Scaffold(
        body: SpNotificationsSheet(
          title: 'Notifications',
          emptyLabel: 'No notifications yet.',
          clearLabel: 'Clear',
          lines: [],
          onClear: null,
        ),
      ),
    );
    expect(find.text('No notifications yet.'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Clear')),
      isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
    );
  });

  _testSemantics('setup exposes wallet history selection and busy progress', (
    tester,
  ) async {
    int? selected;
    await _pump(
      tester,
      SpSetupPage(
        title: 'Silent Payments',
        headline: 'New Silent Payments wallet',
        isBusy: true,
        scanStart: SpScanStartOptions(
          label: 'Wallet history',
          options: const [
            (title: 'New wallet', subtitle: 'Start now'),
            (title: 'Import existing wallet', subtitle: 'Choose a block'),
          ],
          selected: 0,
          onChanged: (value) => selected = value,
        ),
        serversLabel: 'Server',
        servers: const SizedBox.shrink(),
        submit: BullButton.primary(label: 'Create', onPressed: () {}),
      ),
    );
    expect(find.byType(BullLoader), findsOneWidget);
    final option = find.bySemanticsLabel(RegExp('Import existing wallet'));
    expect(
      tester.getSemantics(option),
      isSemantics(
        isButton: true,
        hasSelectedState: true,
        isSelected: false,
        isInMutuallyExclusiveGroup: true,
      ),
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
    'wallet detail dispatches its status, coins and named controls',
    (tester) async {
      var settings = 0;
      var scan = 0;
      var sent = 0;
      var received = 0;
      var coins = 0;
      await _pump(
        tester,
        SpWalletDetailPage(
          copy: const (
            title: 'Silent Payment Wallet',
            settings: 'Wallet settings',
            coins: 'Coins',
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
          status: (
            label: 'Scan behind',
            tone: BullStatusTone.warning,
            onTap: () => scan++,
          ),
          onRefresh: () async {},
          onBack: () {},
          onSettings: () => settings++,
          onCoins: () => coins++,
          onScan: () => scan++,
          onReceive: () => received++,
          onSend: () => sent++,
        ),
      );
      expect(find.text('No activity'), findsOneWidget);
      await tester.tap(find.byTooltip('Wallet settings'));
      await tester.tap(find.bySemanticsLabel('Scan behind'));
      await tester.tap(find.text('Coins'));
      await tester.tap(find.bySemanticsLabel('Receive'));
      await tester.tap(find.bySemanticsLabel('Send'));
      expect(settings, 1);
      expect(scan, 1);
      expect(coins, 1);
      expect(received, 1);
      expect(sent, 1);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    },
  );
}
