import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullDetailsTableItem,
        BullPickerItem,
        BullUiLocalizations,
        bullUiLocalizationsDelegates;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

    Widget page(VoidCallback? onContinue) => SwapView(
      title: 'Swap',
      doneLabel: 'Done',
      description: 'Swap between wallets',
      onBack: () {},
      transferMode: const (
        label: 'Internal Swap',
        value: false,
        onChanged: null,
      ),
      from: const Text('Bitcoin wallet'),
      to: const Text('Liquid wallet'),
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

  testPage('Ark swap lays out the Ark review as resolved copy', (tester) async {
    var continued = false;
    await tester.pumpWidget(
      _app(
        ArkSwapView(
          title: 'Swap',
          onBack: () {},
          description: 'Move between your wallets',
          transferModeLabel: 'Internal Swap',
          fromLabel: 'From',
          from: const Text('Bitcoin wallet'),
          direction: const SizedBox.shrink(),
          toLabel: 'To',
          to: const Text('Ark'),
          amountLabel: 'Amount',
          amount: const Text('125,000 sats'),
          balance: '340,000 sats available',
          maxLabel: 'Max',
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
        SwapConfirmView(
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

  testPage('settings names the fallback switch and delegates changes', (
    tester,
  ) async {
    bool? changed;
    await tester.pumpWidget(
      _app(
        SwapSettingsView(
          title: 'Swaps',
          onBack: () {},
          fallbackLabel: 'Fallback swap provider',
          fallbackDescription: 'Use another provider if Boltz is unavailable.',
          fallbackEnabled: false,
          onFallbackChanged: (value) => changed = value,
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
        SwapRestoreView(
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
        SwapRescueView(
          title: 'Rescue swap',
          onBack: () {},
          details: const [
            BullDetailsTableItem(label: 'Route', displayValue: 'BTC → L-BTC'),
          ],
          warning: (
            title: 'Amount could not be checked',
            description: 'Verify the amounts before restoring.',
          ),
          walletLabel: 'Restore to wallet',
          walletHint: 'Select a wallet',
          wallets: const [
            BullPickerItem(value: 'liquid', label: 'Liquid wallet'),
          ],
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

  testPage('autoswap toggle and thresholds represent supplied state', (
    tester,
  ) async {
    bool? changed;

    Widget page(bool enabled) => AutoSwapSettingsView(
      title: 'Auto Swap Settings',
      doneLabel: 'Done',
      onBack: () {},
      loading: false,
      enabled: enabled,
      enabledLabel: 'Enable Auto Swap',
      onEnabledChanged: (value) => changed = value,
      targetBalance: const Text('50,000 sats'),
      triggerBalance: const Text('150,000 sats'),
      maximumFee: const Text('1.5%'),
      wallet: const Text('Bitcoin wallet'),
    );

    await tester.pumpWidget(_app(page(false)));
    expect(find.text('50,000 sats'), findsNothing);
    final toggle = find.bySemanticsLabel('Enable Auto Swap');
    await tester.tap(toggle);
    expect(changed, isTrue);
    await tester.pumpWidget(_app(page(true)));
    expect(find.text('50,000 sats'), findsOneWidget);
    expect(
      tester.getSemantics(toggle),
      isSemantics(hasToggledState: true, isToggled: true),
    );
    await _checkActions(tester);
  });
}
