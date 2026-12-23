import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountCurrency,
        BullAmountInput,
        BullBrandAssets,
        BullDetailsSkeleton,
        BullFeeSheet,
        BullSwapAmountShimmer,
        BullSwitch,
        BullUiLocalizations,
        bullUiLocalizationsDelegates;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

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

  testPage('settings shows the zero-conf switches only when given', (
    tester,
  ) async {
    final changes = <String>[];
    SwapsSettingsPage page({bool withZeroConf = true}) => SwapsSettingsPage(
      title: 'Swaps',
      onBack: () {},
      autoSwapHeading: 'Auto swap',
      routingHeading: 'Routing',
      fallback: (
        title: 'Fallback swap provider',
        detail: 'Use another provider if Boltz is unavailable.',
        value: false,
        onChanged: (_) {},
      ),
      zeroConfHeading: withZeroConf ? 'Unconfirmed swaps' : null,
      zeroConf: [
        if (withZeroConf) ...[
          (
            title: 'Accept unconfirmed Liquid payments',
            detail: 'Liquid detail',
            value: true,
            onChanged: (value) => changes.add('liquid:$value'),
          ),
          (
            title: 'Accept unconfirmed Bitcoin payments',
            detail: 'Bitcoin detail',
            value: false,
            onChanged: (value) => changes.add('bitcoin:$value'),
          ),
        ],
      ],
      recoveryHeading: 'Recovery',
      recovery: (title: 'Recover a swap', detail: null, onTap: () {}),
    );
    Finder switchNamed(String label) => find.byWidgetPredicate(
      (widget) => widget is BullSwitch && widget.semanticLabel == label,
    );

    await tester.pumpWidget(_app(page()));
    expect(find.text('Unconfirmed swaps'), findsOneWidget);
    final bitcoin = switchNamed('Accept unconfirmed Bitcoin payments');
    await tester.ensureVisible(bitcoin);
    await tester.tap(bitcoin);
    final liquid = switchNamed('Accept unconfirmed Liquid payments');
    await tester.ensureVisible(liquid);
    await tester.tap(liquid);
    expect(changes, ['bitcoin:true', 'liquid:false']);

    await tester.pumpWidget(_app(page(withZeroConf: false)));
    expect(find.text('Unconfirmed swaps'), findsNothing);
    expect(switchNamed('Accept unconfirmed Bitcoin payments'), findsNothing);
  });

  testPage('settings names the fallback switch and delegates changes', (
    tester,
  ) async {
    bool? changed;
    await tester.pumpWidget(
      _app(
        SwapsSettingsPage(
          title: 'Swaps',
          onBack: () {},
          autoSwapHeading: 'Auto swap',
          routingHeading: 'Routing',
          fallback: (
            title: 'Fallback swap provider',
            detail: 'Use another provider if Boltz is unavailable.',
            value: false,
            onChanged: (value) => changed = value,
          ),
          recoveryHeading: 'Recovery',
          recovery: (title: 'Recover a swap', detail: null, onTap: () {}),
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
        SwapRestorePage(
          title: 'Swap Restore',
          onBack: () {},
          emptyLabel: 'No swaps',
          actionableLabel: '1 swap to recover',
          recoverableTitle: 'Recoverable',
          allTitle: 'All swaps',
          recoverable: [
            SwapRestoreRowData(
              kind: 'Cross Chain',
              shortId: 'demo-chain',
              detail: '124,081 sats',
              completedLabel: 'Completed',
              onRescue: () => opened = true,
            ),
          ],
          others: const [
            SwapRestoreRowData(
              kind: 'Lightning Receive',
              shortId: 'demo-ln',
              detail: '40,000 sats',
              completedLabel: 'Completed',
            ),
          ],
        ),
      ),
    );
    final actionable = find.bySemanticsLabel(
      'Cross Chain, demo-chain, 124,081 sats',
    );
    final completed = find.bySemanticsLabel(
      'Lightning Receive, demo-ln, 40,000 sats, Completed',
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
          title: 'Rescue swap',
          onBack: () {},
          details: const (
            created: (label: 'Created', value: '2026-12-01 14:32'),
            identifier: (
              label: 'Transfer ID',
              value: 'sample-id',
              copiedMessage: 'Copied to clipboard',
            ),
            type: (label: 'Type', value: 'Cross-chain'),
            status: (label: 'Transfer status', value: 'Pending'),
            providerLockup: null,
            ownLockup: null,
            route: (label: 'Route', value: 'BTC → L-BTC'),
          ),
          warning: (
            title: 'Amount could not be checked',
            description: 'Verify the amounts before restoring.',
          ),
          walletLabel: 'Restore to wallet',
          walletHint: 'Select a wallet',
          wallets: const [(value: 'liquid', label: 'Liquid wallet')],
          wallet: 'liquid',
          onWalletChanged: (_) {},
          retry: (
            label: 'Check the amount again',
            onPressed: () => retried = true,
          ),
          rescueLabel: 'Restore anyway',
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
      title: 'Auto Swap Settings',
      doneLabel: 'Done',
      loading: false,
      ready: ready,
      onBack: () => wentBack = true,
      targetBalance: (
        label: 'Target Balance',
        value: '50000',
        unit: 'sats',
        onToggleUnit: () => unitChanges++,
        error: null,
        description: 'Target description',
        focusNode: null,
        onChanged: (_) {},
      ),
      triggerBalance: (
        label: 'Maximum Balance',
        value: '150000',
        unit: 'sats',
        onToggleUnit: () {},
        error: null,
        description: 'Maximum description',
        focusNode: null,
        onChanged: (_) {},
      ),
      maximumFee: (
        label: 'Max Swap Fee',
        value: '1.5',
        unit: '%',
        onToggleUnit: null,
        error: null,
        description: 'Fee description',
        focusNode: null,
        onChanged: (_) {},
      ),
      wallet: (
        label: 'Recipient Bitcoin Wallet',
        requiredLabel: null,
        value: 'savings',
        items: const [
          (
            value: 'savings',
            label: 'Bitcoin savings',
            logo: BullBrandAssets.mark,
          ),
          (
            value: 'reserve',
            label: 'Bitcoin reserve',
            logo: BullBrandAssets.mark,
          ),
        ],
        hint: 'Select wallet',
        validator: null,
        description: 'Wallet description',
        descriptionIsError: false,
        onChanged: (value) => walletChanged = value,
      ),
    );

    await tester.pumpWidget(_app(page(false)));
    expect(find.text('Target Balance'), findsNothing);
    await tester.pumpWidget(_app(page(true)));
    expect(find.text('Target Balance'), findsOneWidget);
    expect(find.text('Bitcoin savings'), findsOneWidget);
    await tester.ensureVisible(find.text('Bitcoin savings'));
    await tester.tap(find.text('Bitcoin savings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bitcoin reserve'));
    await tester.pumpAndSettle();
    expect(walletChanged, 'reserve');
    await tester.ensureVisible(find.text('Target Balance'));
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
}
