import 'package:bull_ui/testing.dart'
    show bullAmountHasLabel, testBullThemeData;
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountCurrency,
        BullAmountInputValue,
        BullAmountScope,
        BullAmountSnapshot,
        BullAmountInput,
        BullDetailsSkeleton,
        BullDropdown,
        BullFeeSheet,
        BullSwapAmountShimmer,
        BullUiLocalizations,
        bullUiLocalizationsDelegates;
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:primitives/primitives.dart'
    show BitcoinUnit, ConvertAmount, FormatAmount, Sats;
import 'package:swap_pages/swap_pages.dart';

Finder _amount(String label) =>
    find.byWidgetPredicate((widget) => bullAmountHasLabel(widget, label));

final _delegates = [
  SwapLocalizations.delegate,
  ...bullUiLocalizationsDelegates,
];

Widget _app(Widget page) => MaterialApp(
  theme: testBullThemeData(Brightness.light),
  localizationsDelegates: _delegates,
  supportedLocales: SwapLocalizations.supportedLocales,
  home: page,
);

Future<void> _checkActions(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
}

List<String> _semanticsAmounts(WidgetTester tester, Finder page) {
  final root = tester.getSemantics(page).owner?.rootSemanticsNode;
  if (root == null) fail('Expected a populated semantics tree');
  final strings = <String>[];
  bool visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    strings.addAll([data.label, data.value]);
    node.visitChildren(visit);
    return true;
  }

  visit(root);
  return strings;
}

void _expectNoAmount(List<String> semantics, Iterable<String> amounts) {
  for (final amount in amounts) {
    expect(semantics, everyElement(isNot(contains(amount))), reason: amount);
  }
}

Iterable<String> _bitcoinMagnitudes(int sats) => [
  '$sats',
  FormatAmount.decimal(sats),
  FormatAmount.reviewMagnitude(
    sats,
    .btc,
    locale: 'en',
    showAmount: true,
    hiddenAmount: '',
  ),
];

Widget _internalReview({
  ({String currency, double rate})? fiat,
  double? transferFeePercent,
  bool hideAmounts = false,
  bool confirming = false,
  VoidCallback? onConfirm,
}) => BullAmountScope(
  snapshot: BullAmountSnapshot(
    unit: BitcoinUnit.sats,
    hideAmounts: hideAmounts,
    isReady: true,
  ),
  writeUnit: (_) async => true,
  child: SwapConfirmPage(
    external: false,
    amount: '100,000 sats',
    confirming: confirming,
    onBack: () {},
    details: const SizedBox.shrink(),
    onAction: onConfirm,
    internalReview: (
      amountSats: 99549,
      unit: BitcoinUnit.sats,
      fiat: fiat,
      fromWalletName: 'Bitcoin Wallet',
      debitSats: 100017,
      destinationWalletName: 'Instant Payment Wallet',
      id: 'demo-swap-id-0123456789',
      fees: (
        rows: [
          (kind: SwapFeeLineKind.lockupNetworkFee, sats: 17),
          (kind: SwapFeeLineKind.receiveNetworkFee, sats: 23),
          (kind: SwapFeeLineKind.serverNetworkFees, sats: 178),
          (kind: SwapFeeLineKind.transferFee, sats: 250),
        ],
        totalSats: 468,
        afterTotal: [(kind: SwapFeeLineKind.amountToReceive, sats: 99549)],
        transferFeePercent: transferFeePercent,
      ),
      warnings: [],
    ),
  ),
);

Widget _shownAmounts(Widget child) => BullAmountScope(
  snapshot: const BullAmountSnapshot(
    unit: BitcoinUnit.sats,
    hideAmounts: false,
    isReady: true,
  ),
  writeUnit: (_) async => true,
  child: child,
);

void main() {
  void testPage(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await body(tester);
      } finally {
        semantics.dispose();
      }
    });
  }

  testPage('the swap server password exposes neither value nor length', (
    tester,
  ) async {
    const input = 'synthetic-password';
    final edits = <String>[];
    String address = '';
    String password = '';
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SwapServerEditorContent(
              defaultHost: 'swap.example',
              address: (
                value: address,
                onChanged: (value) => setState(() {
                  address = value;
                  password = '';
                }),
              ),
              invalidAddress: false,
              username: (value: '', onChanged: (_) {}),
              password: (
                value: password,
                onChanged: (value) => setState(() {
                  password = value;
                  edits.add(value);
                }),
              ),
              onSave: null,
              onReset: null,
            ),
          ),
        ),
      ),
    );
    final editors = find.byType(EditableText);
    expect(editors, findsNWidgets(3));
    final editor = editors.last;
    await tester.enterText(editor, input);
    await tester.pump();
    expect(edits, [input]);
    expect(find.bySemanticsLabel('Password'), findsOneWidget);
    final data = tester.getSemantics(editor).getSemanticsData();
    expect(data.label, 'Password');
    expect(data.flagsCollection.isTextField, isTrue);
    expect(data.flagsCollection.isObscured, isTrue);
    expect(data.value, isEmpty);
    await tester.enterText(editors.first, 'another.example');
    await tester.pump();
    expect(tester.widget<EditableText>(editor).controller.text, isEmpty);
    expect(edits, [input]);
  });

  testPage('swap renders resolved wallets and exposes disabled Continue', (
    tester,
  ) async {
    var continued = false;

    Widget page(VoidCallback? onContinue) => SwapPage(
      transferMode: const (value: false, onChanged: null),
      wallets: const Column(
        children: [Text('Bitcoin wallet'), Text('Liquid wallet')],
      ),
      amount: const Text('125,000 sats'),
      balance: const Text('340,000 sats available'),
      onContinue: onContinue,
    );

    await tester.pumpWidget(_app(page(null)));
    expect(find.text('Bitcoin wallet'), findsOneWidget);
    expect(find.text('Liquid wallet'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Continue')),
      isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
    );
    await tester.pumpWidget(_app(page(() => continued = true)));
    await tester.tap(find.bySemanticsLabel('Continue'));
    expect(continued, isTrue);
    await _checkActions(tester);
  });

  testPage('swap shows amount shimmer while initializing and hides errors', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const SwapPage(
          initializing: true,
          transferMode: (value: false, onChanged: null),
          wallets: SizedBox.shrink(),
          amount: Text('Price unavailable'),
          balance: Text('Available balance …'),
        ),
      ),
    );
    expect(find.byType(BullSwapAmountShimmer), findsOneWidget);
    expect(find.text('Price unavailable'), findsNothing);
    expect(find.text('Available balance …'), findsNothing);
  });

  testPage(
    'SwapWalletPairField surfaces validation below attached destination',
    (tester) async {
      final formKey = GlobalKey<FormState>();
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Form(
              key: formKey,
              child: SwapWalletPairField<String>(
                unit: BitcoinUnit.sats,
                selectedFrom: null,
                fromWallets: const [],
                onFromChanged: (_) {},
                showTo: false,
                attachedDestination: const Text(
                  'Attached external destination',
                ),
              ),
            ),
          ),
        ),
      );
      expect(formKey.currentState?.validate(), isFalse);
      await tester.pump();
      final destination = find.text('Attached external destination');
      final error = find.text('Please select a wallet to swap from');
      expect(error, findsWidgets);
      final errorBelow = find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      );
      expect(errorBelow, findsOneWidget);
      expect(
        tester.getTopLeft(errorBelow).dy,
        greaterThan(tester.getTopLeft(destination).dy),
      );
    },
  );

  testPage('BullAmountInput does not flash Price unavailable while loading', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: BullAmountInput(
            hero: true,
            canonicalUnit: BitcoinUnit.sats,
            amountController: controller,
            initialCurrencyCode: 'USD',
            defaultCurrencyCode: 'USD',
            currencies: const [
              BullAmountCurrency(code: 'USD', decimals: 2, loading: true),
            ],
          ),
        ),
      ),
    );
    expect(find.textContaining('Price unavailable'), findsNothing);

    await tester.pumpWidget(
      _app(
        Scaffold(
          body: BullAmountInput(
            hero: true,
            canonicalUnit: BitcoinUnit.sats,
            amountController: controller,
            initialCurrencyCode: 'USD',
            defaultCurrencyCode: 'USD',
            currencies: const [BullAmountCurrency(code: 'USD', decimals: 2)],
          ),
        ),
      ),
    );
    expect(find.textContaining('Price unavailable'), findsOneWidget);
  });

  testPage('Ark swap lays out the Ark review as resolved copy', (tester) async {
    var continued = false;
    await tester.pumpWidget(
      _app(
        ArkSwapPage(
          title: 'Swap',
          onBack: () {},
          wallets: const Column(
            children: [Text('Bitcoin wallet'), Text('Ark')],
          ),
          amount: const Text('125,000 sats'),
          balance: '340,000 sats available',
          feeReview: 'Review network fees next',
          continueLabel: 'Continue',
          onContinue: () => continued = true,
        ),
      ),
    );
    expect(find.text('Review network fees next'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Continue'));
    expect(continued, isTrue);
    await _checkActions(tester);
  });

  testPage('confirm shows the quoted amount and invokes the action', (
    tester,
  ) async {
    var confirmed = false;
    await tester.pumpWidget(
      _app(
        SwapConfirmPage(
          external: false,
          amount: '125,000 sats',
          conversion: '125.00 CAD at 14:32',
          onBack: () {},
          details: const Text('BTC → L-BTC'),
          onAction: () => confirmed = true,
        ),
      ),
    );
    expect(find.text('125,000 sats'), findsOneWidget);
    expect(find.text('125.00 CAD at 14:32'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Confirm')),
      isSemantics(isButton: true, isEnabled: true, hasTapAction: true),
    );
    await tester.tap(find.bySemanticsLabel('Confirm'));
    expect(confirmed, isTrue);
    await _checkActions(tester);
  });

  testPage(
    'internal swap reviews the credit, copies the full ID and opens fees',
    (tester) async {
      final clipboard = <Object?>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') clipboard.add(call.arguments);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      var confirmed = false;
      await tester.pumpWidget(
        _app(_internalReview(onConfirm: () => confirmed = true)),
      );
      expect(find.text('+99,549'), findsOneWidget);
      expect(_amount('−100,017 sats'), findsOneWidget);
      expect(find.text('Instant Payment Wallet'), findsOneWidget);
      expect(find.text('Send Amount'), findsNothing);
      expect(find.text('Receive Amount'), findsNothing);
      expect(find.text('Swap fee'), findsNothing);
      expect(find.byIcon(Icons.copy), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Confirm Swap')),
        isSemantics(isHeader: true),
      );
      final id = find.bySemanticsLabel('Transfer ID, demo-swap-id-0123456789');
      final fees = find.bySemanticsLabel('Fees: −468 sats');
      for (final control in [id, fees, find.bySemanticsLabel('Confirm')]) {
        expect(
          tester.getSemantics(control),
          isSemantics(isButton: true, hasTapAction: true),
        );
      }
      await _checkActions(tester);
      await tester.longPress(id);
      await tester.pumpAndSettle();
      expect(clipboard, [
        {'text': 'demo-swap-id-0123456789'},
      ]);
      expect(find.text('Copied to clipboard'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byType(BullFeeSheet), findsNothing);
      await tester.tap(fees);
      await tester.pumpAndSettle();
      expect(find.byType(BullFeeSheet), findsOneWidget);
      final total = find.text('Total fees');
      final settlement = _amount('+99,549 sats');
      expect(
        tester.getTopLeft(settlement).dy,
        greaterThan(tester.getTopLeft(total).dy),
      );
      expect(_amount('−17 sats'), findsOneWidget);
      expect(_amount('−23 sats'), findsOneWidget);
      expect(_amount('−178 sats'), findsOneWidget);
      expect(_amount('−250 sats'), findsOneWidget);
      Navigator.of(tester.element(settlement)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Confirm'));
      expect(confirmed, isTrue);
    },
  );

  testPage('internal swap confirmation uses an inert loading skeleton', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_internalReview(confirming: true)));
    expect(find.byType(BullDetailsSkeleton), findsOneWidget);
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    expect(find.bySemanticsLabel('Confirm'), findsNothing);
  });

  testPage('settings shows the zero-conf switches only when given', (
    tester,
  ) async {
    final changes = <String>[];
    SwapsSettingsPage page({bool withZeroConf = true}) => SwapsSettingsPage(
      onBack: () {},
      zeroConf: withZeroConf
          ? (
              liquid: (
                value: true,
                onChanged: (value) => changes.add('liquid:$value'),
              ),
              bitcoin: (
                value: false,
                onChanged: (value) => changes.add('bitcoin:$value'),
              ),
            )
          : null,
      onRecover: () {},
    );

    await tester.pumpWidget(_app(page()));
    expect(find.text('Unconfirmed swaps'), findsOneWidget);
    final bitcoin = find.bySemanticsLabel(
      'Accept unconfirmed Bitcoin payments',
    );
    await tester.ensureVisible(bitcoin);
    await tester.tap(bitcoin);
    final liquid = find.bySemanticsLabel('Accept unconfirmed Liquid payments');
    await tester.ensureVisible(liquid);
    await tester.tap(liquid);
    expect(changes, ['bitcoin:true', 'liquid:false']);

    await tester.pumpWidget(_app(page(withZeroConf: false)));
    expect(find.text('Unconfirmed swaps'), findsNothing);
    expect(
      find.bySemanticsLabel('Accept unconfirmed Bitcoin payments'),
      findsNothing,
    );
  });

  testPage('settings offers the two swap providers and delegates the choice', (
    tester,
  ) async {
    int? changed;
    await tester.pumpWidget(
      _app(
        SwapsSettingsPage(
          onBack: () {},
          providerOverride: (
            selectedIndex: 0,
            onChanged: (value) => changed = value,
          ),
          onRecover: () {},
        ),
      ),
    );
    expect(find.bySemanticsLabel('Fallback swap provider'), findsNothing);
    expect(find.text('Boltz'), findsOneWidget);
    expect(find.text('Trusted provider'), findsNothing);
    await _checkActions(tester);
    await tester.tap(find.text('Swap provider'));
    await tester.pumpAndSettle();
    expect(find.text('Auto'), findsNothing);
    await tester.tap(find.text('Trusted provider'));
    await tester.pumpAndSettle();
    expect(changed, 1);
  });

  testPage('settings shows the trusted provider when it is the choice', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        SwapsSettingsPage(
          onBack: () {},
          providerOverride: (selectedIndex: 1, onChanged: (_) {}),
          onRecover: () {},
        ),
      ),
    );
    expect(find.text('Trusted provider'), findsOneWidget);
    expect(find.text('Boltz'), findsNothing);
    await _checkActions(tester);
  });

  testPage('restore exposes actionable and completed rows distinctly', (
    tester,
  ) async {
    var opened = false;
    await tester.pumpWidget(
      _app(
        _shownAmounts(
          SwapRestorePage(
            onBack: () {},
            actionableCount: 1,
            recoverable: [
              SwapRestoreRowData(
                kind: SwapRestoreKind.crossChain,
                shortId: 'demo-chain',
                amountSat: 124081,
                date: DateTime(2026, 12, 1),
                onRescue: () => opened = true,
              ),
            ],
            others: [
              SwapRestoreRowData(
                kind: SwapRestoreKind.lightningReceive,
                shortId: 'demo-ln',
                amountSat: 40000,
                date: DateTime(2026, 11, 29),
              ),
            ],
          ),
        ),
      ),
    );
    final actionable = find.bySemanticsLabel(
      'Cross-chain, demo-chain, 124,081 sats · 2026-12-01',
    );
    final completed = find.bySemanticsLabel(
      'Lightning Receive, demo-ln, 40,000 sats · 2026-11-29, Completed',
    );
    expect(
      tester.getSemantics(actionable),
      isSemantics(isButton: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(completed),
      isNot(isSemantics(hasTapAction: true)),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('RECOVERABLE')),
      isSemantics(isHeader: true),
    );
    await tester.tap(actionable);
    expect(opened, isTrue);
    await _checkActions(tester);
  });

  testPage('rescue shows the lockup warning and delegates retry', (
    tester,
  ) async {
    var retried = false;
    await tester.pumpWidget(
      _app(
        SwapRescuePage(
          onBack: () {},
          details: (
            createdAt: DateTime(2026, 12, 1, 14, 32),
            id: 'sample-id',
            kind: SwapRestoreKind.crossChain,
            isRescuable: true,
            providerLockupSats: null,
            ownLockupSats: null,
            route: 'BTC → L-BTC',
          ),
          warning: SwapRescueWarningKind.unverifiedLockup,
          wallets: const [(value: 'liquid', name: 'Liquid wallet')],
          wallet: 'liquid',
          onWalletChanged: (_) {},
          onRetry: () => retried = true,
        ),
      ),
    );
    expect(find.text('Amount could not be checked'), findsOneWidget);
    final walletField = find.byType(BullDropdown<String>);
    await tester.ensureVisible(walletField);
    final box = tester.getRect(walletField);
    final label = tester.getRect(find.text('RESTORE TO WALLET'));
    final value = tester.getRect(find.text('Liquid wallet'));
    expect(label.top, greaterThanOrEqualTo(box.top));
    expect(label.bottom, lessThan(value.top));
    expect(value.bottom, lessThanOrEqualTo(box.bottom));
    final retry = find.bySemanticsLabel('Check the amount again');
    expect(
      tester.getSemantics(retry),
      isSemantics(isButton: true, hasTapAction: true),
    );
    await tester.tap(retry);
    expect(retried, isTrue);
    await _checkActions(tester);
  });

  testPage('autoswap target accepts pasted grouped sats as raw digits', (
    tester,
  ) async {
    final changes = <String>[];
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: AutoSwapBalanceInput(
            label: 'Target Instant Wallet Balance',
            value: '',
            unit: BitcoinUnit.sats,
            onChanged: changes.add,
            onToggleUnit: null,
          ),
        ),
      ),
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': '12,345'};
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final editor = find.byType(EditableText);
    await tester.tap(editor);
    await tester.pump();
    await tester
        .state<EditableTextState>(editor)
        .pasteText(SelectionChangedCause.toolbar);
    await tester.pump();
    expect(
      tester
          .widget<BullAmountInput>(find.byType(BullAmountInput))
          .amountController
          .text,
      '12345',
    );
    expect(changes, ['12345']);
  });

  testPage('autoswap thresholds and wallet represent supplied state', (
    tester,
  ) async {
    var wentBack = false;
    var unitChanges = 0;
    String? walletChanged;

    Widget page(bool ready) => AutoSwapSettingsPage(
      loading: false,
      ready: ready,
      onBack: () => wentBack = true,
      unit: BitcoinUnit.sats,
      onToggleUnit: () => unitChanges++,
      targetBalance: (
        value: '50000',
        minimumSatsError: null,
        onChanged: (_) {},
      ),
      triggerBalance: (value: '150000', tooLowError: false, onChanged: (_) {}),
      maximumFee: (value: '1.5', maximumPercentError: null, onChanged: (_) {}),
      wallet: (
        value: 'savings',
        items: const [
          (value: 'savings', name: 'Bitcoin savings'),
          (value: 'reserve', name: 'Bitcoin reserve'),
        ],
        onChanged: (value) => walletChanged = value,
      ),
    );

    await tester.pumpWidget(_app(page(false)));
    expect(find.text('Target Instant Wallet Balance'), findsNothing);
    await tester.pumpWidget(_app(page(true)));
    final targetBalanceField = find.byWidgetPredicate(
      (widget) =>
          widget is BullAmountInput &&
          widget.label == 'Target Instant Wallet Balance',
    );
    expect(targetBalanceField, findsOneWidget);
    expect(find.text('Bitcoin savings'), findsOneWidget);
    await tester.ensureVisible(find.text('Bitcoin savings'));
    await tester.tap(find.text('Bitcoin savings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bitcoin reserve'));
    await tester.pumpAndSettle();
    expect(walletChanged, 'reserve');
    await tester.ensureVisible(targetBalanceField);
    final unitSwitch = find.bySemanticsLabel('Show this amount in BTC').first;
    expect(
      tester.getSemantics(unitSwitch),
      isSemantics(isButton: true, hasTapAction: true),
    );
    final bounds = tester.getRect(unitSwitch);
    expect(bounds.size.shortestSide, greaterThanOrEqualTo(48));
    await tester.tapAt(bounds.topLeft + const Offset(2, 2));
    expect(unitChanges, 1);
    await tester.tap(find.byTooltip('Back'));
    expect(wentBack, isTrue);
    await _checkActions(tester);
  });

  for (final locale in const [
    Locale.fromSubtags(languageCode: 'hi', scriptCode: 'Latn'),
    Locale('bn'),
    Locale('ar'),
  ]) {
    testWidgets('settings summary keeps the app amount format in $locale', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(Brightness.light),
          locale: locale,
          localizationsDelegates: _delegates,
          supportedLocales: SwapLocalizations.supportedLocales,
          home: SwapsSettingsPage(
            onBack: () {},
            autoSwap: (value: true, onChanged: (_) {}),
            autoSwapEditor: (
              triggerBalanceSats: 1234567,
              targetBalanceSats: 100000,
              feePercent: 1.5,
              walletName: 'Secure Bitcoin',
              onTap: () {},
            ),
            onRecover: () {},
          ),
        ),
      );
      final copy = SwapLocalizations.of(
        tester.element(find.byType(SwapsSettingsPage)),
      );
      final resolved = Localizations.localeOf(
        tester.element(find.byType(SwapsSettingsPage)),
      );
      expect(resolved, locale);
      expect(copy.localeName, locale.toString());
      // The app's own call before the page owned the formatting.
      final percent = (NumberFormat.percentPattern(
        copy.localeName,
      )..maximumFractionDigits = 2).format(0.015);
      expect(
        find.text(
          copy.swapSettingsAutoSwapSummary(
            FormatAmount.sats(1234567),
            FormatAmount.sats(100000),
            percent,
            'Secure Bitcoin',
          ),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
    });
  }

  for (final locale in const [
    Locale.fromSubtags(languageCode: 'hi', scriptCode: 'Latn'),
    Locale('bn'),
    Locale('ar'),
  ]) {
    testWidgets('rescue lockups and dates keep the app format in $locale', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(Brightness.light),
          locale: locale,
          localizationsDelegates: _delegates,
          supportedLocales: SwapLocalizations.supportedLocales,
          home: BullAmountScope(
            snapshot: const BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: false,
              isReady: true,
            ),
            writeUnit: (_) async => true,
            child: SwapRescuePage(
              onBack: () {},
              details: (
                createdAt: DateTime(2026, 12, 1, 4, 5),
                id: 'sample-id',
                kind: SwapRestoreKind.crossChain,
                isRescuable: true,
                providerLockupSats: 1234567,
                ownLockupSats: 100000,
                route: 'BTC → L-BTC',
              ),
              wallets: const [(value: 'liquid', name: 'Liquid wallet')],
              wallet: 'liquid',
              onWalletChanged: (_) {},
            ),
          ),
        ),
      );
      expect(
        Localizations.localeOf(tester.element(find.byType(SwapRescuePage))),
        locale,
      );
      // The former view called these directly, whatever the language.
      expect(_amount(FormatAmount.sats(1234567)), findsOneWidget);
      expect(_amount(FormatAmount.sats(100000)), findsOneWidget);
      expect(find.text('2026-12-01 04:05'), findsOneWidget);
    });

    testWidgets('restore rows keep the app format in $locale', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(Brightness.light),
          locale: locale,
          localizationsDelegates: _delegates,
          supportedLocales: SwapLocalizations.supportedLocales,
          home: BullAmountScope(
            snapshot: const BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: false,
              isReady: true,
            ),
            writeUnit: (_) async => true,
            child: SwapRestorePage(
              onBack: () {},
              actionableCount: 1,
              recoverable: [
                SwapRestoreRowData(
                  kind: SwapRestoreKind.crossChain,
                  shortId: 'demo-chain',
                  amountSat: 1234567,
                  date: DateTime(2026, 12, 1),
                  onRescue: () {},
                ),
              ],
            ),
          ),
        ),
      );
      expect(
        Localizations.localeOf(tester.element(find.byType(SwapRestorePage))),
        locale,
      );
      expect(
        find.text('${FormatAmount.sats(1234567)} · 2026-12-01'),
        findsOneWidget,
      );
    });
  }

  testWidgets('restore masks row amounts while hidden or unavailable', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final (hide, ready) in [(true, true), (false, false), (false, true)]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(Brightness.light),
          localizationsDelegates: _delegates,
          supportedLocales: SwapLocalizations.supportedLocales,
          home: BullAmountScope(
            snapshot: BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: hide,
              isReady: ready,
            ),
            writeUnit: (_) async => true,
            child: SwapRestorePage(
              onBack: () {},
              actionableCount: 1,
              recoverable: [
                SwapRestoreRowData(
                  kind: SwapRestoreKind.crossChain,
                  shortId: 'demo-chain',
                  amountSat: 1234567,
                  date: DateTime(2026, 12, 1),
                  onRescue: () {},
                ),
              ],
              others: [
                SwapRestoreRowData(
                  kind: SwapRestoreKind.crossChain,
                  shortId: 'resolved-chain',
                  amountSat: 7654321,
                  date: DateTime(2026, 12, 2),
                  onRescue: null,
                ),
              ],
            ),
          ),
        ),
      );
      final copy = BullUiLocalizations.of(
        tester.element(find.byType(SwapRestorePage)),
      );
      final visible = !hide && ready;
      expect(
        find.text('${FormatAmount.sats(1234567)} · 2026-12-01'),
        visible ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('${copy.amountHidden} · 2026-12-01'),
        visible ? findsNothing : findsOneWidget,
      );
      final semantics = _semanticsAmounts(tester, find.byType(SwapRestorePage));
      for (final (id, sats) in [
        ('demo-chain', 1234567),
        ('resolved-chain', 7654321),
      ]) {
        expect(
          semantics,
          contains(
            contains(
              '$id, ${visible ? FormatAmount.sats(sats) : copy.amountHidden}',
            ),
          ),
        );
        if (!visible) _expectNoAmount(semantics, _bitcoinMagnitudes(sats));
      }
    }
    handle.dispose();
  });

  testWidgets('the fee breakdown names the provider rate and the fiat value '
      'of every line, and the Fees row has no fiat', (tester) async {
    const rate = 1000000.0;
    String fiat(int sats) =>
        FormatAmount.fiat(ConvertAmount.satsToFiat(sats, rate), 'CAD');
    await tester.pumpWidget(
      _app(
        _internalReview(
          fiat: (currency: 'CAD', rate: rate),
          transferFeePercent: 0.25,
        ),
      ),
    );
    expect(find.text(fiat(468), findRichText: true), findsNothing);
    await tester.tap(find.bySemanticsLabel('Fees: −468 sats'));
    await tester.pumpAndSettle();
    expect(find.text('Swap fee (0.25%)'), findsOneWidget);
    expect(find.text('Swap fee'), findsNothing);
    for (final sats in [17, 23, 178, 250]) {
      expect(_amount('−$sats sats'), findsOneWidget);
      expect(find.text(fiat(sats), findRichText: true), findsOneWidget);
    }
    expect(find.text(fiat(468), findRichText: true), findsOneWidget);
    expect(find.text(fiat(99549), findRichText: true), findsOneWidget);
  });

  testWidgets('the fee breakdown stays in sats without a rate, a price or '
      'shown amounts', (tester) async {
    await tester.pumpWidget(_app(_internalReview()));
    await tester.tap(find.bySemanticsLabel('Fees: −468 sats'));
    await tester.pumpAndSettle();
    expect(find.text('Swap fee'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    expect(_amount('−250 sats'), findsOneWidget);
    expect(find.textContaining('CAD'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      _app(
        _internalReview(
          fiat: (currency: 'CAD', rate: 100000),
          transferFeePercent: 0.25,
          hideAmounts: true,
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Fees: ')));
    await tester.pumpAndSettle();
    expect(find.text('Swap fee (0.25%)'), findsOneWidget);
    expect(find.textContaining('0.25 CAD'), findsNothing);
    expect(_amount('−250 sats'), findsNothing);
    expect(find.textContaining('250 sats', findRichText: true), findsNothing);
  });

  testWidgets('confirmation fiat follows the raw rate and the hide setting', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    const rate = 98765.43;
    // The former app formatting: currency format of the converted amount.
    final expected = FormatAmount.fiat(
      ConvertAmount.satsToFiat(99549, rate),
      'CAD',
    );
    await tester.pumpWidget(
      _app(_internalReview(fiat: (currency: 'CAD', rate: rate))),
    );
    expect(find.textContaining(expected, findRichText: true), findsOneWidget);
    await tester.pumpWidget(
      _app(
        _internalReview(fiat: (currency: 'CAD', rate: rate), hideAmounts: true),
      ),
    );
    expect(find.textContaining(expected, findRichText: true), findsNothing);
    _expectNoAmount(_semanticsAmounts(tester, find.byType(SwapConfirmPage)), [
      ..._bitcoinMagnitudes(99549),
      FormatAmount.fiatMagnitude(ConvertAmount.satsToFiat(99549, rate)),
    ]);
    await tester.pumpWidget(
      _app(_internalReview(fiat: (currency: '', rate: rate))),
    );
    expect(find.textContaining(expected, findRichText: true), findsNothing);
    await tester.pumpWidget(_app(_internalReview()));
    expect(find.textContaining(expected, findRichText: true), findsNothing);
    handle.dispose();
  });

  testWidgets('rescue masks lockups while amounts are hidden or unavailable', (
    tester,
  ) async {
    for (final (hide, ready) in [(true, true), (false, false)]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(Brightness.light),
          localizationsDelegates: _delegates,
          supportedLocales: SwapLocalizations.supportedLocales,
          home: BullAmountScope(
            snapshot: BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: hide,
              isReady: ready,
            ),
            writeUnit: (_) async => true,
            child: SwapRescuePage(
              onBack: () {},
              details: (
                createdAt: DateTime(2026, 12, 1, 14, 32),
                id: 'sample-id',
                kind: SwapRestoreKind.crossChain,
                isRescuable: true,
                providerLockupSats: 118000,
                ownLockupSats: 125000,
                route: 'BTC → L-BTC',
              ),
              wallets: const [],
              onWalletChanged: (_) {},
            ),
          ),
        ),
      );
      expect(find.textContaining('118,000'), findsNothing);
      expect(find.textContaining('125,000'), findsNothing);
    }
  });

  for (final (locale, intlLocale) in const [
    (Locale.fromSubtags(languageCode: 'hi', scriptCode: 'Latn'), 'en'),
    (Locale('bn'), 'bn'),
    (Locale('ar'), 'ar'),
  ]) {
    testWidgets('confirmation formats sats and fees in $locale like the app', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(Brightness.light),
          locale: locale,
          localizationsDelegates: _delegates,
          supportedLocales: SwapLocalizations.supportedLocales,
          home: BullAmountScope(
            snapshot: const BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: false,
              isReady: true,
            ),
            writeUnit: (_) async => true,
            child: SwapConfirmPage(
              external: false,
              amount: '1,234,567 sats',
              onBack: () {},
              onAction: () {},
              internalReview: const (
                amountSats: 1234567,
                unit: BitcoinUnit.sats,
                fiat: null,
                fromWalletName: 'Bitcoin Wallet',
                debitSats: 1235500,
                destinationWalletName: 'Instant Payment Wallet',
                id: 'demo-swap-id-0123456789',
                fees: (
                  rows: [
                    (kind: SwapFeeLineKind.lockupNetworkFee, sats: 100400),
                  ],
                  totalSats: 100933,
                  afterTotal: [
                    (kind: SwapFeeLineKind.amountToReceive, sats: 1234567),
                  ],
                  transferFeePercent: null,
                ),
                warnings: [],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        Localizations.localeOf(tester.element(find.byType(SwapConfirmPage))),
        locale,
      );
      final format = NumberFormat.decimalPattern(intlLocale);
      // The app's own formatting, before the page owned it.
      expect(find.textContaining(format.format(1234567)), findsWidgets);
      expect(_amount('−${format.format(1235500)} sats'), findsOneWidget);
      final fees = find.bySemanticsLabel(
        RegExp('−${RegExp.escape(format.format(100933))} sats'),
      );
      expect(fees, findsWidgets);
      await tester.tap(_amount('−${format.format(100933)} sats'));
      await tester.pumpAndSettle();
      expect(_amount('−${format.format(100400)} sats'), findsOneWidget);
      expect(_amount('+${format.format(1234567)} sats'), findsOneWidget);
    });
  }

  testWidgets('confirmation hides sats and fees while amounts are hidden', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.light),
        localizationsDelegates: _delegates,
        supportedLocales: SwapLocalizations.supportedLocales,
        home: _internalReview(hideAmounts: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('100,017'), findsNothing);
    expect(find.textContaining('468'), findsNothing);
    expect(find.textContaining('99,549'), findsNothing);
  });

  group('SwapAmountField', () {
    testWidgets(
      'keeps a rejected fiat edit until the supplied amount changes',
      (tester) async {
        final entries = <BullAmountInputValue>[];
        final limit = Sats.maxBitcoinSupply;
        final quote = (
          code: 'USD',
          decimals: 2,
          price: 1.0,
          priceAt: DateTime(2026),
        );
        Widget page(
          String inputText, {
          bool rejected = false,
          bool max = false,
        }) => _app(
          BullAmountScope(
            snapshot: const BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: false,
              isReady: true,
              startInFiat: true,
              defaultCurrencyCode: 'USD',
            ),
            writeUnit: (_) async => true,
            child: Builder(
              builder: (context) => SwapPage(
                transferMode: (value: false, onChanged: null),
                wallets: const SizedBox.shrink(),
                amount: SwapAmountField(
                  canonicalUnit: BitcoinUnit.sats,
                  inputText: inputText,
                  readOnly: false,
                  defaultCurrencyCode: 'USD',
                  isLiquid: false,
                  isMax: max,
                  maxLoading: false,
                  maxAmountSat: BigInt.from(400000000),
                  currencies: [quote],
                  onEntryChanged: entries.add,
                ),
                balance: const SizedBox.shrink(),
                error: rejected
                    ? SwapFormErrorContent(
                        message: SwapLocalizations.of(context)
                            .swapErrorAmountAboveMaximum('$limit'),
                      )
                    : null,
              ),
            ),
          ),
        );

        await tester.pumpWidget(page('100000000'));
        await tester.pump();
        final field = find.byType(EditableText);
        String text() => tester.widget<EditableText>(field).controller.text;
        expect(text(), '1.00');

        const overSupply = '21000001';
        await tester.enterText(field, overSupply);
        await tester.pump();
        final edit = entries.lastWhere((entry) => entry.isEdit);
        expect(edit.currencyCode, 'USD');
        expect(edit.sats, greaterThan(limit));

        // A rejection changes only the error, not the bloc's canonical amount.
        await tester.pumpWidget(page('100000000', rejected: true));
        final copy = SwapLocalizations.of(tester.element(field));
        expect(
          find.text(copy.swapErrorAmountAboveMaximum('$limit')),
          findsOneWidget,
        );
        expect(text(), overSupply);
        await tester.enterText(field, '21000000');
        expect(entries.lastWhere((entry) => entry.isEdit).sats, limit);

        await tester.pumpWidget(page('200000000'));
        expect(text(), '2.00');
        await tester.pumpWidget(page('400000000', max: true));
        expect(text(), '400000000');
      },
    );

    Future<void> pump(
      WidgetTester tester,
      String inputText,
      List<BullAmountInputValue> entries,
    ) => tester.pumpWidget(
      _app(
        Scaffold(
          body: SwapAmountField(
            canonicalUnit: BitcoinUnit.sats,
            inputText: inputText,
            readOnly: false,
            defaultCurrencyCode: null,
            isLiquid: false,
            isMax: false,
            maxLoading: false,
            maxAmountSat: null,
            currencies: const [],
            onEntryChanged: entries.add,
          ),
        ),
      ),
    );

    testWidgets('owns its controller and follows the supplied text', (
      tester,
    ) async {
      final entries = <BullAmountInputValue>[];
      await pump(tester, '1000', entries);
      await tester.pump();
      final field = find.byType(EditableText);
      await tester.enterText(field, '2500');
      await tester.pump();
      expect(entries.last.isEdit, isTrue);
      expect(entries.last.sats, BigInt.from(2500));
      // The parent echoes what it was told: the typed text is kept.
      await pump(tester, '2500', entries);
      await tester.pump();
      expect(tester.widget<EditableText>(field).controller.text, '2500');
      // A change that did not come from typing replaces the field's text.
      await pump(tester, '700', entries);
      await tester.pump();
      expect(tester.widget<EditableText>(field).controller.text, '700');
    });
  });

  group('SwapAvailableBalance', () {
    Future<void> pump(
      WidgetTester tester, {
      required BitcoinUnit unit,
      required int? sats,
      bool loading = false,
    }) => tester.pumpWidget(
      _app(
        _shownAmounts(
          Scaffold(
            body: SwapAvailableBalance(
              unit: unit,
              sats: sats,
              loading: loading,
              onMax: () {},
            ),
          ),
        ),
      ),
    );

    testWidgets('formats the raw balance through primitives', (tester) async {
      await pump(tester, unit: BitcoinUnit.sats, sats: 1234567);
      expect(find.text(FormatAmount.sats(1234567)), findsOneWidget);
    });

    testWidgets('shows an ellipsis while loading', (tester) async {
      await pump(tester, unit: BitcoinUnit.sats, sats: null, loading: true);
      expect(find.text('…'), findsOneWidget);
    });

    testWidgets('says plainly when the balance failed to load', (tester) async {
      await pump(tester, unit: BitcoinUnit.btc, sats: null);
      expect(find.text('…'), findsNothing);
      final copy = SwapLocalizations.of(
        tester.element(find.byType(SwapAvailableBalance)),
      );
      expect(find.text(copy.walletLoadFailed), findsOneWidget);
    });
  });

  group('swap form balances follow the hide setting', () {
    for (final (unit, hide, ready) in [
      for (final unit in [BitcoinUnit.sats, BitcoinUnit.btc]) ...[
        (unit, false, true),
        (unit, true, true),
        (unit, false, false),
      ],
    ]) {
      testWidgets('${unit.code} balances with hidden=$hide and ready=$ready', (
        tester,
      ) async {
        final visible = !hide && ready;
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(
          _app(
            BullAmountScope(
              snapshot: BullAmountSnapshot(
                unit: unit,
                hideAmounts: hide,
                isReady: ready,
              ),
              writeUnit: (_) async => true,
              child: Scaffold(
                body: Column(
                  children: [
                    SwapWalletPairField<String>(
                      unit: unit,
                      selectedFrom: 'btc',
                      fromWallets: const [
                        (
                          value: 'btc',
                          name: 'Secure Bitcoin',
                          network: 'Bitcoin',
                          balanceSats: 340000,
                        ),
                      ],
                      onFromChanged: (_) {},
                      selectedTo: 'liquid',
                      toWallets: const [
                        (
                          value: 'liquid',
                          name: 'Instant payments',
                          network: 'Liquid',
                          balanceSats: 275000,
                        ),
                      ],
                      onToChanged: (_) {},
                    ),
                    SwapAvailableBalance(
                      unit: unit,
                      sats: 340000,
                      loading: false,
                      onMax: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final copy = BullUiLocalizations.of(
          tester.element(find.byType(SwapAvailableBalance)),
        );
        final semantics = _semanticsAmounts(tester, find.byType(Scaffold));
        for (final (sats, network) in [
          (340000, 'Bitcoin'),
          (275000, 'Liquid'),
        ]) {
          final amount = unit == BitcoinUnit.sats
              ? FormatAmount.sats(sats)
              : FormatAmount.btc(ConvertAmount.satsToBtc(sats));
          expect(
            find.text('$network · $amount'),
            visible ? findsWidgets : findsNothing,
          );
          if (visible) {
            expect(semantics, contains(contains('$network · $amount')));
          } else {
            _expectNoAmount(semantics, _bitcoinMagnitudes(sats));
          }
        }
        expect(
          find.textContaining(copy.amountHidden),
          visible ? findsNothing : findsWidgets,
        );
        handle.dispose();
      });
    }
  });
}
