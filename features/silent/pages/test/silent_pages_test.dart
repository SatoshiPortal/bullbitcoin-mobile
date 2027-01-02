import 'package:silent_pages/silent_pages.dart'
    show
        SilentLocalizations,
        SpCoinSourceDisplay,
        SpCoinStatusDisplay,
        SpCoinsPage,
        SpHeaderValidationDisplay,
        SpHeaderValidationPage,
        SpNotificationsSheet,
        SpReceivePage,
        SpScanPage,
        SpScanNudgeCard,
        SpScanStartDisplay,
        SpScanStartSection,
        SpScanStatusSection,
        SpSettingsPage,
        SpSetupPage,
        SpTransactionDirectionDisplay,
        SpTransactionPage,
        SpTransactionStatusDisplay,
        SpWalletDetailPage,
        SpWalletHeroScanStatus,
        SpWalletScanStatusDisplay;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, Widget page, {Locale? locale}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: const [
        SilentLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      supportedLocales: BullUiLocalizations.supportedLocales,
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
  testWidgets('the scan note starts at its content edge without an info icon', (
    tester,
  ) async {
    final now = DateTime(2026, 1, 2);
    var scans = 0;
    await _pump(
      tester,
      Scaffold(
        body: SpScanNudgeCard(
          lastScannedAt: now.subtract(const Duration(minutes: 8)),
          clock: now,
          onScan: () => scans++,
        ),
      ),
    );
    final notice = find.byType(BullNotice);
    final body = tester.widget<BullNotice>(notice).body;
    final row = find.descendant(of: notice, matching: find.byType(Row)).first;
    expect(find.byIcon(BullIcons.infoOutline), findsNothing);
    expect(tester.getTopLeft(find.text(body)).dx, tester.getTopLeft(row).dx);
    await tester.tap(find.text('Scan'));
    expect(scans, 1);
  });

  _testSemantics('coin rows show their resolved confirmation status', (
    tester,
  ) async {
    var backs = 0;
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.arguments case {'text': final String value}
          when call.method == 'Clipboard.setData') {
        copied.add(value);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    const txId =
        '000000000000000000000000000000000000000000000000000000000000dead';
    await _pump(
      tester,
      SpCoinsPage(
        coins: const [
          (
            amountSat: 42000,
            txId: txId,
            vout: 0,
            blockHeight: 900001,
            source: SpCoinSourceDisplay.sp,
            status: SpCoinStatusDisplay.unspent,
          ),
        ],
        onBack: () => backs++,
      ),
    );
    expect(find.text('42,000 SATS', findRichText: true), findsOneWidget);
    expect(find.bySemanticsLabel('42,000 sats'), findsNothing);
    expect(find.byTooltip('Unspent'), findsOneWidget);
    expect(find.text('No coins yet'), findsNothing);
    final rowAction = find.bySemanticsLabel(
      RegExp(r'^View outpoint .+, 42,000 sats'),
    );
    expect(
      tester.getSemantics(rowAction),
      isSemantics(isButton: true, hasTapAction: true, hasLongPressAction: true),
    );
    await tester.tap(find.byTooltip('Back'));
    expect(backs, 1);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    final coin = find.textContaining('· Block 900001');
    await tester.longPress(coin);
    await tester.pump();
    expect(copied, ['$txId:0']);
    expect(find.byType(BullValueSheet), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tap(coin);
    await tester.pumpAndSettle();
    final sheet = tester.widget<BullValueSheet>(find.byType(BullValueSheet));
    expect(sheet.value, '$txId:0');
  });

  _testSemantics('invalid chain warns and offers the server action', (
    tester,
  ) async {
    var opened = 0;
    await _pump(
      tester,
      SpHeaderValidationPage(
        status: SpHeaderValidationDisplay.invalidChain,
        progress: 0.9,
        currentBlock: 9,
        totalBlock: 10,
        onOpenSettings: () => opened++,
      ),
    );
    expect(
      find.text(
        'This server does not follow the real Bitcoin chain. Switch to another Electrum server in the settings.',
      ),
      findsOneWidget,
    );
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
          reusableAddress: 'sp1qdemo-page-test-invalid',
          taprootAddress: '',
          isAutoScanEnabled: false,
          isLoading: false,
          onGenerate: () => generated++,
        ),
      );
      expect(
        tester.widget<BullQrCode>(find.byType(BullQrCode)).data,
        'sp1qdemo-page-test-invalid',
      );
      expect(find.bySemanticsLabel('QR Code'), findsOneWidget);
      expect(find.byIcon(BullIcons.contentCopy), findsNothing);
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is BullValueLink &&
              widget.value == 'sp1qdemo-page-test-invalid',
        ),
      );
      await tester.pumpAndSettle();
      final sheet = find.byType(BullValueSheet);
      expect(
        tester.widget<BullValueSheet>(sheet).value,
        'sp1qdemo-page-test-invalid',
      );
      Navigator.of(tester.element(sheet)).pop();
      await tester.pumpAndSettle();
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

  _testSemantics('scan ruler starts at a known birthday, within its range', (
    tester,
  ) async {
    int? height;
    await _pump(
      tester,
      SpScanPage(
        autoScanEnabled: false,
        content: SpScanStartSection(
          minBirthday: 895000,
          tip: 900000,
          initialHeight: 897000,
          onStart: (selected) => height = selected,
        ),
      ),
    );
    // Every earlier block stays selectable: the birthday is only the default.
    expect(find.bySemanticsLabel('Earliest'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Start scan from 897000'));
    expect(height, 897000);

    for (final (initial, shown) in [(1, 895000), (999999, 900000)]) {
      await _pump(
        tester,
        SpScanPage(
          autoScanEnabled: false,
          content: SpScanStartSection(
            key: ValueKey(initial),
            minBirthday: 895000,
            tip: 900000,
            initialHeight: initial,
            onStart: (_) {},
          ),
        ),
      );
      expect(find.bySemanticsLabel('Start scan from $shown'), findsOneWidget);
    }
  });

  _testSemantics('scan ruler updates the height sent to the existing action', (
    tester,
  ) async {
    int? height;
    await _pump(
      tester,
      SpScanPage(
        autoScanEnabled: false,
        content: SpScanStartSection(
          minBirthday: 895000,
          tip: 900000,
          onStart: (selected) => height = selected,
        ),
      ),
    );
    expect(find.bySemanticsLabel('Start scan from 895000'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('1 week'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Start scan from 898992'));
    expect(height, 898992);
  });

  _testSemantics(
    'the scan action stops while scanning is on, starts while off',
    (tester) async {
      final tapped = <String>[];
      Widget page({required bool isOn}) => SpScanPage(
        autoScanEnabled: isOn,
        content: SpScanStatusSection.resume(
          blocksBehind: 12,
          isAutoScanEnabled: isOn,
          onScan: () => tapped.add('start'),
          onStop: () => tapped.add('stop'),
        ),
      );
      await _pump(tester, page(isOn: true));
      expect(find.text('Scanning is on'), findsOneWidget);
      expect(find.bySemanticsLabel('Start scan'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Stop'));

      await _pump(tester, page(isOn: false));
      expect(find.text('Scanning is off'), findsOneWidget);
      expect(find.bySemanticsLabel('Stop'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Start scan'));
      expect(tapped, ['stop', 'start']);
    },
  );

  _testSemantics('settings rows dispatch and a disabled delete stays inert', (
    tester,
  ) async {
    final opened = <String>[];
    bool? autoScan;
    await _pump(
      tester,
      SpSettingsPage(
        minScanAmountSat: 500,
        autoScanEnabled: false,
        onAutoScanChanged: (value) => autoScan = value,
        headerValidationStatus: SpHeaderValidationDisplay.valid,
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
    expect(find.text('500 SATS', findRichText: true), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => bullAmountHasLabel(widget, '500 sats'),
      ),
      findsOneWidget,
    );
    for (final label in [
      'Server settings',
      'Minimum scan amount',
      'Scan',
      'Header validation',
      'Clear scan state',
      'Notifications (debug)',
    ]) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
    }
    expect(opened, ['servers', 'min', 'scan', 'headers', 'clear', 'console']);
    await tester.tap(find.byType(BullSwitch));
    expect(autoScan, isTrue);
    await tester.ensureVisible(find.text('Delete Silent Payments wallet'));
    await tester.tap(
      find.text('Delete Silent Payments wallet'),
      warnIfMissed: false,
    );
    expect(opened, hasLength(6));
  });

  testWidgets('settings formats Hinglish minimum scan amount with localeName', (
    tester,
  ) async {
    await _pump(
      tester,
      SpSettingsPage(
        minScanAmountSat: 123456,
        autoScanEnabled: false,
        onAutoScanChanged: (_) {},
        headerValidationStatus: SpHeaderValidationDisplay.valid,
        onBack: () {},
        onServers: () {},
        onMinScan: () {},
        onScan: () {},
        onHeaderValidation: () {},
        onClear: () {},
        onConsole: () {},
        onDelete: null,
      ),
      locale: const Locale.fromSubtags(languageCode: 'hi', scriptCode: 'Latn'),
    );
    expect(find.textContaining('1,23,456'), findsOneWidget);
    expect(find.textContaining('123,456'), findsNothing);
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
    SpScanStartDisplay? selected;
    await _pump(
      tester,
      SpSetupPage(
        isBusy: true,
        isCreating: false,
        scanStart: SpScanStartDisplay.fromNow,
        onScanStartChanged: (value) => selected = value,
        servers: const [],
        onEditServers: () {},
        onCreate: () {},
      ),
    );
    expect(
      tester
          .widget<BullFadingLinearProgress>(
            find.byType(BullFadingLinearProgress),
          )
          .trigger,
      isTrue,
    );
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
    expect(selected, SpScanStartDisplay.earlierBlock);
  });

  _testSemantics(
    'transaction offers verification and close on their own controls',
    (tester) async {
      var validation = 0;
      var closed = 0;
      await _pump(
        tester,
        SpTransactionPage(
          direction: SpTransactionDirectionDisplay.receive,
          status: SpTransactionStatusDisplay.confirmedUnverified,
          amountSat: 42000,
          hideAmounts: false,
          txId: '000000000000000000000000000000000000000000000000000000000000dead',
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

  for (final hidden in [false, true]) {
    _testSemantics('transaction fee keeps its sign and mask ($hidden)', (
      tester,
    ) async {
      await _pump(
        tester,
        SpTransactionPage(
          direction: SpTransactionDirectionDisplay.send,
          status: SpTransactionStatusDisplay.unconfirmed,
          amountSat: 42000,
          hideAmounts: hidden,
          txId: '000000000000000000000000000000000000000000000000000000000000dead',
          feeSat: 150,
          onClose: () {},
        ),
      );
      final label = hidden ? '**' : '−150 sats';
      final fee = find.descendant(
        of: find.byType(BullTextLink),
        matching: find.bySemanticsLabel(label),
      );
      if (!hidden) {
        expect(find.text('−150 SATS', findRichText: true), findsOneWidget);
      }
      await tester.tap(fee);
      await tester.pumpAndSettle();
      final sheet = find.byType(BullFeeSheet);
      expect(sheet, findsOneWidget);
      final value = find.descendant(
        of: sheet,
        matching: find.text(hidden ? '**' : '−150 SATS', findRichText: true),
      );
      expect(value, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.bySemanticsLabel(label)),
        findsOneWidget,
      );
      if (hidden) {
        expect(find.textContaining('150', findRichText: true), findsNothing);
        expect(find.bySemanticsLabel(RegExp('150')), findsNothing);
      }
    });
  }

  testWidgets('transaction formats Hinglish amounts with English grouping', (
    tester,
  ) async {
    await _pump(
      tester,
      SpTransactionPage(
        direction: SpTransactionDirectionDisplay.receive,
        status: SpTransactionStatusDisplay.verified,
        amountSat: 123456,
        hideAmounts: false,
        txId:
            '000000000000000000000000000000000000000000000000000000000000dead',
        onClose: () {},
      ),
      locale: const Locale.fromSubtags(languageCode: 'hi', scriptCode: 'Latn'),
    );
    expect(find.textContaining('123,456'), findsOneWidget);
    expect(find.textContaining('1,23,456'), findsNothing);
  });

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
          balance: const Text('42,000 sats'),
          isLoading: false,
          historyByDay: const {},
          status: const SpWalletHeroScanStatus(
            SpWalletScanStatusDisplay.behind,
          ),
          onRefresh: () async {},
          onBack: () {},
          onSettings: () => settings++,
          onCoins: () => coins++,
          onScan: () => scan++,
          onHeaderValidation: () {},
          onReceive: () => received++,
          onSend: () => sent++,
        ),
      );
      expect(find.text('No transactions yet.'), findsOneWidget);
      await tester.tap(find.byTooltip('Silent Payments Wallet Settings'));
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
