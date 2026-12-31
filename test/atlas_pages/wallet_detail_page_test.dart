import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show BitcoinPriceLocalizations, WalletFiatBalance;
import 'package:overview_pages/overview_pages.dart'
    show
        OverviewLocalizations,
        WalletDetailBalanceAmount,
        WalletDetailBalanceCard,
        WalletDetailPage;
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionHistoryDirection,
        TransactionHistoryRow,
        TransactionHistoryRowData,
        TransactionHistoryStatusData,
        TransactionsLocalizations,
        WalletHistorySyncIndicator;

import 'dart:ui' show SemanticsAction, SemanticsRole;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> mount(
    WidgetTester tester, {
    bool watchOnly = false,
    bool loading = false,
    bool unavailable = false,
    bool hidden = false,
    bool longHistory = false,
    String walletName = 'Savings',
    double textScale = 1,
    double topInset = 0,
    AppThemeType theme = AppThemeType.light,
    VoidCallback? onSettings,
    VoidCallback? onReceive,
    VoidCallback? onSend,
    Future<void> Function()? onRefresh,
    Widget? syncingIndicator,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(top: topInset);
    tester.view.viewPadding = tester.view.padding;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
        theme: AppTheme.themeData(theme),
        localizationsDelegates: const [
          BitcoinPriceLocalizations.delegate,
          OverviewLocalizations.delegate,
          TransactionsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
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
            wallet: (
              name: walletName,
              balanceSat: loading || unavailable ? null : 21000,
              isLoading: loading,
              isLiquid: false,
              watchOnly: watchOnly,
            ),
            settingsTooltip: 'Wallet settings',
            onSettings: onSettings ?? () {},
            unavailableMessage: 'Balance unavailable',
            onRefresh: (_) async => await onRefresh?.call(),
            balanceCard: (_) => WalletDetailBalanceCard(
              identityLabel: watchOnly ? 'Watch-Only' : null,
              balanceText: const WalletDetailBalanceAmount(balanceSat: 21000),
              fiatBalance: WalletFiatBalance(
                fieldManual: true,
                formattedAmount: '21.00',
                hideAmounts: hidden,
                currency: 'USD',
                currencies: const [(code: 'USD', label: 'USD')],
                onCurrencyChanged: (_) {},
              ),
            ),
            consolidation: (_) => const SizedBox.shrink(),
            coinsEntry: (_) =>
                const SizedBox(key: ValueKey('coins entry'), height: 32),
            liquidDisclosure: (_) => const SizedBox.shrink(),
            history: (_) => longHistory
                ? SliverList.builder(
                    itemCount: 50,
                    itemBuilder: (_, index) =>
                        SizedBox(height: 64, child: Text('Movement $index')),
                  )
                : const SliverToBoxAdapter(),
            receiveLabel: 'Receive',
            sendLabel: 'Send',
            onReceive: onReceive ?? () {},
            onSend: onSend ?? () {},
            syncingIndicator: syncingIndicator,
          ),
        ),
      ),
    );
    await tester.pump();
    if (loading || syncingIndicator != null) {
      // The route must finish opening, but the loading shimmer/sync bar never settles.
      await tester.pump(const Duration(seconds: 1));
    } else {
      await tester.pumpAndSettle();
    }
  }

  for (final loading in [true, false]) {
    testWidgets('wallet fallback uses patterned chrome (loading: $loading)', (
      tester,
    ) async {
      await mount(
        tester,
        loading: loading,
        unavailable: !loading,
        topInset: 54,
      );
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(BullPatternBackground), findsOneWidget);
      expect(find.byTooltip('Wallet settings'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byTooltip('Back')).dy,
        greaterThanOrEqualTo(54),
      );
      expect(
        find.text('Balance unavailable'),
        loading ? findsNothing : findsOneWidget,
      );
    });
  }

  for (final theme in AppThemeType.values) {
    testWidgets('wallet chrome stays below the status inset in $theme', (
      tester,
    ) async {
      var opened = false;
      await mount(
        tester,
        longHistory: true,
        topInset: 54,
        theme: theme,
        onSettings: () => opened = true,
      );
      final back = find.byTooltip('Back');
      final settings = find.byTooltip('Wallet settings');
      final initial = tester.getRect(back);
      expect(initial.top, greaterThanOrEqualTo(54));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -630));
      await tester.pumpAndSettle();
      expect(find.byType(WalletDetailBalanceCard).hitTestable(), findsNothing);
      expect(back.hitTestable(), findsOneWidget);
      expect(tester.getRect(back), initial);
      expect(settings.hitTestable(), findsOneWidget);
      final overlay = find.ancestor(
        of: back,
        matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
      );
      final style = tester
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(overlay.first)
          .value;
      expect(style.statusBarIconBrightness, Brightness.light);
      expect(style.statusBarBrightness, Brightness.dark);
      await tester.tap(settings);
      expect(opened, isTrue);
    });
  }

  testWidgets(
    'field manual keeps wallet-local controls accessible without the eye',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await mount(tester, watchOnly: true, hidden: true);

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
                  of: find.text('SEND'),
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
          localizationsDelegates: const [
            BitcoinPriceLocalizations.delegate,
            OverviewLocalizations.delegate,
            TransactionsLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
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
                    networkLabel: 'Bitcoin',
                    signedSats: 75000,
                    status: const TransactionHistoryStatusData(
                      '2 hours ago',
                      stateLabel: 'Confirmed',
                    ),
                    onTap: () {},
                  ),
                  title: 'Received',
                  subtitle: '7:08 PM',
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('7:08 PM'), findsOneWidget);
      expect(find.text('Bitcoin'), findsNothing);
      expect(find.text('+75,000 SATS', findRichText: true), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Confirmed')), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('a long wallet name is ellipsized at 200% text', (tester) async {
    const name = 'My long-term savings wallet for several financial goals';
    final semantics = tester.ensureSemantics();
    try {
      await mount(tester, walletName: name, textScale: 2);
      final title = tester.widget<Text>(find.text(name.toUpperCase()));
      expect(title.maxLines, 1);
      expect(title.overflow, TextOverflow.ellipsis);
      expect(find.bySemanticsLabel(name), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('a masked balance has a readable semantic value', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await mount(tester, hidden: true);
      final balance = find.bySemanticsLabel('Show this amount in BTC');
      expect(tester.getSemantics(balance).value, 'Amount hidden');
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('history stacks a long amount at 320 dp and 200% text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          BitcoinPriceLocalizations.delegate,
          OverviewLocalizations.delegate,
          TransactionsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            body: BullAmountScope(
              snapshot: const BullAmountSnapshot(
                unit: .sats,
                hideAmounts: false,
                isReady: true,
              ),
              writeUnit: (_) async => true,
              child: TransactionHistoryRow(
                TransactionHistoryRowData(
                  key: const ValueKey('long-amount'),
                  direction: .incoming,
                  networkLabel: 'Bitcoin',
                  signedSats: 2100000000000000,
                  status: const TransactionHistoryStatusData('Confirmed'),
                  onTap: () {},
                ),
                title: 'Received',
              ),
            ),
          ),
        ),
      ),
    );
    final amount = find.text('+2,100,000,000,000,000 SATS', findRichText: true);
    expect(tester.takeException(), isNull);
    expect(
      tester.getTopLeft(amount).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Confirmed')).dy),
    );
    expect(tester.getTopRight(amount).dx, lessThanOrEqualTo(320));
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
        expect(find.byTooltip('Hide amounts'), findsNothing);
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
      // Wallet homes keep the transparent top bar free of a refresh line.
      expect(body.showProgress, isFalse);
      expect(find.byKey(const ValueKey('bull-refresh-progress')), findsNothing);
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

  testWidgets(
    'Secure Bitcoin syncing bar sits beneath the hero and above coins',
    (tester) async {
      await mount(
        tester,
        syncingIndicator: const WalletHistorySyncIndicator(
          isSyncing: true,
          label: 'Syncing history',
        ),
      );
      final hero = find.byType(WalletDetailBalanceCard);
      final syncBar = find.byType(WalletHistorySyncIndicator);
      final coins = find.byKey(const ValueKey('coins entry'));
      expect(syncBar, findsOneWidget);
      expect(
        tester.getTopLeft(syncBar).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(hero).dy),
      );
      expect(
        tester.getBottomLeft(syncBar).dy,
        lessThanOrEqualTo(tester.getTopLeft(coins).dy),
      );
    },
  );
}
