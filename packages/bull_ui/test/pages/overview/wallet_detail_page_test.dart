import 'dart:ui' show SemanticsAction, SemanticsRole;

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> mount(
    WidgetTester tester, {
    bool watchOnly = false,
    bool loading = false,
    bool fieldManual = false,
    bool hidden = false,
    VoidCallback? onSettings,
    VoidCallback? onReceive,
    VoidCallback? onSend,
    Future<void> Function()? onRefresh,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: bullUiLocalizationsDelegates,
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: const Scaffold(body: Text('Wallet home')),
      ),
    );
    navigator.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => BullAmountScope(
          snapshot: BullAmountSnapshot(
            unit: .sats,
            hideAmounts: hidden,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: WalletDetailPage(
            fieldManual: fieldManual,
            wallet: (
              name: 'Savings',
              balanceSat: loading ? null : 21000,
              isLoading: loading,
              isLiquid: false,
              watchOnly: watchOnly,
            ),
            settingsTooltip: 'Wallet settings',
            onSettings: onSettings ?? () {},
            unavailableMessage: 'Balance unavailable',
            onRefresh: (_) async => await onRefresh?.call(),
            balanceCard: (_) => fieldManual
                ? WalletDetailBalanceCard.fieldManual(
                    identityLabel: watchOnly ? 'Watch-Only' : null,
                    balanceText: const WalletDetailBalanceAmount(
                      balanceSat: 21000,
                      fieldManual: true,
                    ),
                    fiatBalance: WalletFiatBalance(
                      fieldManual: true,
                      formattedAmount: r'$21.00 USD',
                      hideAmounts: hidden,
                      tooltip: 'Default currency',
                      currency: 'USD',
                      currencies: const [(code: 'USD', label: 'USD')],
                      onCurrencyChanged: (_) {},
                    ),
                  )
                : Row(
                    mainAxisAlignment: .center,
                    children: [
                      const WalletDetailBalanceAmount(balanceSat: 21000),
                      EyeToggle(
                        hideAmounts: false,
                        showLabel: 'Show amounts',
                        hideLabel: 'Hide amounts',
                        onChanged: (_) {},
                      ),
                    ],
                  ),
            consolidation: (_) => const SizedBox.shrink(),
            coinsEntry: (_) =>
                const SizedBox(key: ValueKey('coins entry'), height: 32),
            liquidDisclosure: (_) => const SizedBox.shrink(),
            history: (_) => const SliverToBoxAdapter(),
            receiveLabel: 'Receive',
            sendLabel: 'Send',
            onReceive: onReceive ?? () {},
            onSend: onSend ?? () {},
          ),
        ),
      ),
    );
    await tester.pump();
    if (loading) {
      // The route must finish opening, but the loading shimmer never settles.
      await tester.pump(const Duration(seconds: 1));
    } else {
      await tester.pumpAndSettle();
    }
  }

  testWidgets(
    'field manual keeps wallet-local controls accessible without the eye',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await mount(tester, fieldManual: true, watchOnly: true, hidden: true);

        expect(find.text('SAVINGS'), findsOneWidget);
        expect(find.text('Watch-Only'), findsOneWidget);
        expect(find.text('**'), findsOneWidget);
        expect(find.byTooltip('Hide amounts'), findsNothing);
        expect(find.byTooltip('Back'), findsOneWidget);
        expect(find.byTooltip('Wallet settings'), findsOneWidget);
        expect(find.byIcon(BullIcons.arrowUpward), findsOneWidget);
        expect(find.byIcon(Icons.crop_free), findsNothing);
        expect(
          tester
              .widget<BullButton>(
                find.ancestor(
                  of: find.text('Send'),
                  matching: find.byType(BullButton),
                ),
              )
              .disabled,
          isTrue,
        );
        final balance = find.bySemanticsLabel('Show this amount in BTC');
        expect(
          tester
              .getSemantics(balance)
              .getSemanticsData()
              .hasAction(SemanticsAction.customAction),
          isTrue,
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('flat row keeps confirmation in semantics without a rail badge', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: bullUiLocalizationsDelegates,
          home: Scaffold(
            body: BullAmountScope(
              snapshot: const BullAmountSnapshot(
                unit: .sats,
                hideAmounts: false,
                isReady: true,
              ),
              writeUnit: (_) async => true,
              child: Builder(
                builder: (context) => TransactionHistoryRow(
                  TransactionHistoryRowData(
                    key: const ValueKey('test-transfer'),
                    direction: TransactionHistoryDirection.incoming,
                    networkColor: context.bull.tertiary,
                    networkLabel: 'Bitcoin',
                    signedSats: 75000,
                    status: const TransactionHistoryStatusData(
                      '2 hours ago',
                      stateLabel: 'Confirmed',
                    ),
                    onTap: () {},
                  ),
                  flatTitle: 'Received',
                  flatSubtitle: '7:08 PM',
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('7:08 PM'), findsOneWidget);
      expect(find.text('Bitcoin'), findsNothing);
      expect(find.text('+75,000 sats'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Confirmed')), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    } finally {
      semantics.dispose();
    }
  });

  for (final watchOnly in [false, true]) {
    testWidgets('detail names its controls and exposes watch-only send '
        'state ($watchOnly)', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final calls = <String>[];
        await mount(
          tester,
          watchOnly: watchOnly,
          onSettings: () => calls.add('settings'),
          onReceive: () => calls.add('receive'),
          onSend: () => calls.add('send'),
        );

        final title = find.bySemanticsLabel('Savings');
        expect(title, findsOneWidget);
        expect(
          tester
              .getSemantics(title)
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isTrue,
        );
        final back = find.byTooltip('Back');
        final settings = find.byTooltip('Wallet settings');
        final receive = find.bySemanticsLabel('Receive');
        final send = find.bySemanticsLabel('Send');
        for (final control in [back, settings, receive, send]) {
          expect(control, findsOneWidget);
        }
        expect(find.byTooltip('Hide amounts'), findsOneWidget);
        final amount = find.bySemanticsLabel('Show this amount in BTC');
        expect(amount, findsOneWidget);
        expect(
          tester
              .getSemantics(amount)
              .getSemanticsData()
              .customSemanticsActionIds,
          contains(
            CustomSemanticsAction.getIdentifier(
              const CustomSemanticsAction(
                label: 'Change the default unit everywhere',
              ),
            ),
          ),
        );
        expect(
          tester.getSemantics(send),
          matchesSemantics(
            label: 'Send',
            isButton: true,
            hasEnabledState: true,
            isEnabled: !watchOnly,
            hasTapAction: !watchOnly,
            isFocusable: !watchOnly,
            hasFocusAction: !watchOnly,
            textDirection: TextDirection.ltr,
          ),
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

        await tester.tap(settings);
        await tester.tap(receive);
        await tester.tap(send, warnIfMissed: !watchOnly);
        expect(calls, ['settings', 'receive', if (!watchOnly) 'send']);
        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(find.text('Wallet home'), findsOneWidget);
        expect(find.byType(WalletDetailPage), findsNothing);
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets('a wallet still loading exposes a busy indicator', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await mount(tester, loading: true);

      final shimmer = find.byType(BullShimmerBox);
      expect(shimmer, findsOneWidget);
      expect(
        tester.getSemantics(shimmer),
        matchesSemantics(
          role: SemanticsRole.loadingSpinner,
          isLiveRegion: true,
        ),
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('the named Refresh action refreshes without a drag', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      var refreshes = 0;
      await mount(tester, onRefresh: () async => refreshes++);

      final refresh = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Refresh'),
      );
      final control = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.customSemanticsActions?.keys.any(
                  (action) =>
                      CustomSemanticsAction.getIdentifier(action) == refresh,
                ) ==
                true,
      );
      expect(control, findsOneWidget);
      final node = tester.getSemantics(control);
      expect(
        node.getSemanticsData().customSemanticsActionIds,
        contains(refresh),
      );
      node.owner?.performAction(node.id, SemanticsAction.customAction, refresh);
      await tester.pumpAndSettle();
      expect(refreshes, 1);

      final body = tester.widget<BullPullableBody>(
        find.byType(BullPullableBody),
      );
      expect(body.showProgress, isTrue);
      final balance = find.byType(WalletDetailBalanceAmount);
      final coins = find.byKey(const ValueKey('coins entry'));
      final balanceAtRest = tester.getRect(balance);
      final coinsAtRest = tester.getRect(coins);
      final drag = await tester.startGesture(
        tester.getCenter(find.byType(CustomScrollView)),
      );
      await drag.moveBy(const Offset(0, 60));
      await drag.moveBy(const Offset(0, 250));
      await tester.pump();
      final displacement = tester.getTopLeft(coins).dy - coinsAtRest.top;
      expect(displacement, greaterThan(80));
      expect(
        tester.getTopLeft(balance).dy - balanceAtRest.top,
        closeTo(displacement * .25, .1),
      );
      expect(refreshes, 1);
      await drag.up();
      await tester.pumpAndSettle();
      expect(refreshes, 2);
      expect(tester.getRect(balance), balanceAtRest);
      expect(tester.getRect(coins), coinsAtRest);
    } finally {
      semantics.dispose();
    }
  });
}
