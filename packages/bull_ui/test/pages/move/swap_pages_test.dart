import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountCurrency,
        BullAmountScope,
        BullAmountSnapshot,
        BullAmountInput,
        BullBrandAssets,
        BullDetailsSkeleton,
        BullFeeSheet,
        BullSwapAmountShimmer,
        BullUiLocalizations,
        bullUiLocalizationsDelegates;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

Widget _app(Widget page) => MaterialApp(
  theme: AppTheme.themeData(AppThemeType.light),
  localizationsDelegates: bullUiLocalizationsDelegates,
  supportedLocales: BullUiLocalizations.supportedLocales,
  home: page,
);

Future<void> _checkActions(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
}

SwapConfirmPage _internalReview({
  bool confirming = false,
  VoidCallback? onConfirm,
}) => SwapConfirmPage(
  title: 'Confirm Swap',
  transferLabel: 'Internal Swap',
  amount: '100,000 sats',
  confirming: confirming,
  onBack: () {},
  details: const SizedBox.shrink(),
  actionLabel: 'Confirm',
  onAction: onConfirm,
  internalReview: const (
    amount: '99,549',
    unit: 'SATS',
    amountsHidden: false,
    fiat: null,
    qualifier: 'Expected credit',
    fromLabel: 'From Bitcoin Wallet',
    debit: '−100,017 sats',
    toLabel: 'To',
    destination: 'Instant Payment Wallet',
    idLabel: 'Swap ID',
    id: 'demo-swap-id-0123456789',
    copiedMessage: 'Copied to clipboard',
    feesLabel: 'Fees',
    fees: (
      title: 'Fee details',
      rows: [
        (label: 'Lockup network fee', value: '−17 sats'),
        (label: 'Receive network fee', value: '−23 sats'),
        (label: 'Server network fees', value: '−178 sats'),
        (label: 'Swap fee', value: '−250 sats'),
      ],
      total: (label: 'Total fees', value: '−468 sats'),
      afterTotal: [(label: 'Expected credit', value: '+99,549 sats')],
      explanation: 'Fee amounts shown are for this payment.',
    ),
    loadingLabel: 'Loading',
    warnings: [],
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

  testPage('swap renders resolved wallets and exposes disabled Continue', (
    tester,
  ) async {
    var continued = false;

    Widget page(VoidCallback? onContinue) => SwapPage(
      title: 'Swap',
      doneLabel: 'Done',
      transferMode: const (value: false, onChanged: null),
      wallets: const Column(
        children: [Text('Bitcoin wallet'), Text('Liquid wallet')],
      ),
      amount: const Text('125,000 sats'),
      balance: const Text('340,000 sats available'),
      continueLabel: 'Continue',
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
          title: 'Swap',
          doneLabel: 'Done',
          initializing: true,
          transferMode: (value: false, onChanged: null),
          wallets: SizedBox.shrink(),
          amount: Text('Price unavailable'),
          balance: Text('Available balance …'),
          continueLabel: 'Continue',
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
                selectedFrom: null,
                fromWallets: const [],
                fromRequiredMessage: 'Select a source wallet',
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
      final error = find.text('Select a source wallet');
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
          title: 'Confirm Swap',
          transferLabel: 'Internal Swap',
          amount: '125,000 sats',
          conversion: '125.00 CAD at 14:32',
          onBack: () {},
          details: const Text('BTC → L-BTC'),
          actionLabel: 'Confirm',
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
      expect(find.text('−100,017 sats'), findsOneWidget);
      expect(find.text('Instant Payment Wallet'), findsOneWidget);
      expect(find.text('Send Amount'), findsNothing);
      expect(find.text('Receive Amount'), findsNothing);
      expect(find.text('Swap fee'), findsNothing);
      expect(find.byIcon(Icons.copy), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Confirm Swap')),
        isSemantics(isHeader: true),
      );
      final id = find.bySemanticsLabel('Swap ID: demo-sw…3456789');
      final fees = find.bySemanticsLabel('Fees: −468 sats');
      for (final control in [id, fees, find.bySemanticsLabel('Confirm')]) {
        expect(
          tester.getSemantics(control),
          isSemantics(isButton: true, hasTapAction: true),
        );
      }
      await _checkActions(tester);
      await tester.tap(id);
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
      final settlement = find.text('+99,549 sats');
      expect(
        tester.getTopLeft(settlement).dy,
        greaterThan(tester.getTopLeft(total).dy),
      );
      expect(find.text('−17 sats'), findsOneWidget);
      expect(find.text('−23 sats'), findsOneWidget);
      expect(find.text('−178 sats'), findsOneWidget);
      expect(find.text('−250 sats'), findsOneWidget);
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

  testPage('settings names the fallback switch and delegates changes', (
    tester,
  ) async {
    bool? changed;
    await tester.pumpWidget(
      _app(
        SwapsSettingsPage(
          onBack: () {},
          fallback: (value: false, onChanged: (value) => changed = value),
          onRecover: () {},
        ),
      ),
    );
    final toggle = find.bySemanticsLabel('Fallback swap provider');
    expect(
      tester.getSemantics(toggle),
      isSemantics(hasToggledState: true, isToggled: false),
    );
    await tester.tap(toggle);
    expect(changed, isTrue);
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
    final retry = find.bySemanticsLabel('Check the amount again');
    expect(
      tester.getSemantics(retry),
      isSemantics(isButton: true, hasTapAction: true),
    );
    await tester.tap(retry);
    expect(retried, isTrue);
    await _checkActions(tester);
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
          (
            value: 'savings',
            name: 'Bitcoin savings',
            logo: BullBrandAssets.mark,
          ),
          (
            value: 'reserve',
            name: 'Bitcoin reserve',
            logo: BullBrandAssets.mark,
          ),
        ],
        onChanged: (value) => walletChanged = value,
      ),
    );

    await tester.pumpWidget(_app(page(false)));
    expect(find.text('Target Instant Wallet Balance'), findsNothing);
    await tester.pumpWidget(_app(page(true)));
    expect(find.text('Target Instant Wallet Balance'), findsOneWidget);
    expect(find.text('Bitcoin savings'), findsOneWidget);
    await tester.ensureVisible(find.text('Bitcoin savings'));
    await tester.tap(find.text('Bitcoin savings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bitcoin reserve'));
    await tester.pumpAndSettle();
    expect(walletChanged, 'reserve');
    await tester.ensureVisible(find.text('Target Instant Wallet Balance'));
    final unitSwitch = find.bySemanticsLabel('Show this amount in BTC').first;
    expect(
      tester.getSemantics(unitSwitch),
      isSemantics(isButton: true, hasTapAction: true),
    );
    final bounds = tester.getRect(unitSwitch);
    expect(bounds.size.shortestSide, greaterThanOrEqualTo(48));
    final badge = find.descendant(
      of: unitSwitch,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.padding ==
                const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
    );
    expect(badge, findsOneWidget);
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
          theme: AppTheme.themeData(AppThemeType.light),
          locale: locale,
          localizationsDelegates: bullUiLocalizationsDelegates,
          supportedLocales: BullUiLocalizations.supportedLocales,
          home: SwapsSettingsPage(
            onBack: () {},
            fallback: (value: false, onChanged: (_) {}),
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
      final copy = BullUiLocalizations.of(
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
          theme: AppTheme.themeData(AppThemeType.light),
          locale: locale,
          localizationsDelegates: bullUiLocalizationsDelegates,
          supportedLocales: BullUiLocalizations.supportedLocales,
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
      expect(find.text(FormatAmount.sats(1234567)), findsOneWidget);
      expect(find.text(FormatAmount.sats(100000)), findsOneWidget);
      expect(find.text('2026-12-01 04:05'), findsOneWidget);
    });

    testWidgets('restore rows keep the app format in $locale', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          locale: locale,
          localizationsDelegates: bullUiLocalizationsDelegates,
          supportedLocales: BullUiLocalizations.supportedLocales,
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
    for (final (hide, ready) in [(true, true), (false, false), (false, true)]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: bullUiLocalizationsDelegates,
          supportedLocales: BullUiLocalizations.supportedLocales,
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
    }
  });

  testWidgets('rescue masks lockups while amounts are hidden or unavailable', (
    tester,
  ) async {
    for (final (hide, ready) in [(true, true), (false, false)]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: bullUiLocalizationsDelegates,
          supportedLocales: BullUiLocalizations.supportedLocales,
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
}
