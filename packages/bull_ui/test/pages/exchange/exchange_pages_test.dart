import 'dart:ui' show SemanticsAction;

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _noop() {}

Future<void> _mount(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: bullUiLocalizationsDelegates,
      theme: ThemeData(
        extensions: testBullExtensions,
        textTheme: testBullTypography.toTextTheme(),
      ),
      home: page,
    ),
  );
}

Future<void> _guidelines(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
}

void _testPage(String description, WidgetTesterCallback body) {
  testWidgets(description, (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await body(tester);
    } finally {
      handle.dispose();
    }
  });
}

void main() {
  _testPage('empty limit orders keeps the inset ink and a full tap target', (
    tester,
  ) async {
    var creates = 0;
    await _mount(
      tester,
      Scaffold(
        body: ExchangeLimitOrdersCard.empty(
          title: 'Limit orders',
          onCreate: () => creates++,
        ),
      ),
    );
    final card = tester.getRect(find.byType(ExchangeLimitOrdersCard));
    final ink = find.byType(InkWell);
    expect(tester.getRect(ink), card.deflate(16));
    final icon = tester.getRect(find.byIcon(Icons.multiline_chart));
    final title = tester.getRect(find.text('Limit orders'));
    expect(title.left - icon.right, 12);
    await _guidelines(tester);

    await tester.tapAt(card.topLeft + const Offset(4, 4));
    expect(creates, 1);
    await tester.tap(find.text('Limit orders'));
    expect(creates, 2);
  });

  for (final (name, control) in [
    ('loading', const BullShimmerLine(width: 48)),
    ('retry', const TextButton(onPressed: _noop, child: Text('Check again'))),
  ]) {
    _testPage('Auto-Buy announces its context while $name', (tester) async {
      await _mount(
        tester,
        Scaffold(
          body: ExchangeDashboardToggleTile.withControl(
            label: 'Deactivate Auto-Buy',
            control: control,
          ),
        ),
      );
      expect(find.bySemanticsLabel('Deactivate Auto-Buy'), findsOneWidget);
      if (name == 'retry') {
        expect(
          tester.getSemantics(find.bySemanticsLabel('Check again')),
          isSemantics(label: 'Check again', isButton: true, hasTapAction: true),
        );
      }
    });
  }

  _testPage(
    'accelerate uses formatted values and separates wait from confirm',
    (tester) async {
      var backs = 0;
      var confirmations = 0;
      await _mount(
        tester,
        ExchangeAcceleratePage(
          confirmExpressWithdrawal: 'Confirm express withdrawal',
          networkFeeExplanation: 'Review the network fee',
          networkFees: 'Network fees',
          estimatedFeeValue: 'Estimated fee',
          networkFeeRate: 'Fee rate',
          confirmationTime: 'Confirmation time',
          confirmationTimeValue: 'Next block',
          waitForFreeWithdrawal: 'Wait for free withdrawal',
          confirmExpress: 'Confirm express',
          networkFee: '1,250 sats',
          estimatedFee: '1.75 CAD',
          feeRate: '5 sat/vB',
          onBack: () => backs++,
          onConfirm: () => confirmations++,
        ),
      );
      expect(find.text('1,250 sats'), findsOneWidget);
      expect(find.text('1.75 CAD'), findsOneWidget);
      await _guidelines(tester);
      await tester.tap(find.byTooltip('Back'));
      await tester.tap(find.bySemanticsLabel('Wait for free withdrawal'));
      await tester.tap(find.bySemanticsLabel('Confirm express'));
      expect(backs, 2);
      expect(confirmations, 1);
    },
  );

  _testPage('access exposes the current toggle state and sign-in action', (
    tester,
  ) async {
    bool? enabled;
    var signIns = 0;
    await _mount(
      tester,
      ExchangeAccessPage(
        settingsTitle: 'Exchange access',
        settingsLabel: 'Exchange features',
        settingsOnHint: 'Access enabled',
        settingsOffHint: 'Access disabled',
        logoutIncomplete: 'Sign-out incomplete',
        retryLogout: 'Finish signing out',
        expiring: 'Session expiring',
        unreadable: 'Access unreadable',
        exchangeTradingRetry: 'Retry',
        reset: 'Reset',
        settingsErrorSavingSetting: 'Could not save',
        settingsAccountSettingsTitle: 'Account settings',
        signIn: 'Sign in',
        showControls: true,
        showIncomplete: false,
        showUnreadable: false,
        showExpiring: false,
        showError: false,
        signedIn: false,
        enabled: true,
        busy: false,
        activationAllowed: true,
        canChange: true,
        description: 'Show trading options',
        onBack: _noop,
        onRetrySignOut: _noop,
        onRetry: _noop,
        onReset: _noop,
        onOpenAccount: _noop,
        onAuthenticate: () => signIns++,
        onChanged: (value) => enabled = value,
      ),
    );
    final toggle = find.bySemanticsLabel('Exchange features');
    expect(
      tester.getSemantics(toggle),
      isSemantics(
        label: 'Exchange features',
        hasToggledState: true,
        isToggled: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    await _guidelines(tester);
    await tester.tap(find.byType(Switch));
    await tester.tap(find.bySemanticsLabel('Sign in'));
    expect(enabled, false);
    expect(signIns, 1);
  });

  _testPage('preferences exposes email state and disables an incomplete save', (
    tester,
  ) async {
    bool? email;
    await _mount(
      tester,
      ExchangeAppSettingsPage(
        settingsAppSettingsTitle: 'App settings',
        preferredLanguageLabel: 'Language',
        defaultCurrencyLabel: 'Currency',
        validationWarning: 'Fill all settings',
        saveButton: 'Save',
        emailNotificationsLabel: 'Email alerts',
        emailNotificationsDescription: 'Receive status updates',
        language: 'en',
        currency: 'CAD',
        emailEnabled: true,
        hasUnsetValues: true,
        retryLabel: 'Retry',
        onBack: _noop,
        onLanguage: (_) {},
        onCurrency: (_) {},
        onEmail: (value) => email = value,
        onSave: () => fail('The incomplete form must not save'),
        languages: const [BullPickerItem(value: 'en', label: 'English')],
        currencies: const [BullPickerItem(value: 'CAD', label: 'CAD')],
      ),
    );
    expect(
      find.bySemanticsLabel(RegExp(r'Language\s+English')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp(r'Currency\s+CAD')), findsOneWidget);
    final toggle = find.bySemanticsLabel('Email alerts');
    expect(toggle, findsOneWidget);
    expect(tester.widget<BullSwitch>(find.byType(BullSwitch)).value, isTrue);
    expect(tester.widget<BullButton>(find.byType(BullButton)).disabled, isTrue);
    await _guidelines(tester);
    await tester.tap(find.byType(Switch));
    expect(email, false);
  });

  _testPage('auth access gate exposes retry and Back without a WebView', (
    tester,
  ) async {
    var retries = 0;
    var exits = 0;
    await _mount(
      tester,
      ExchangeAuthPage.unavailable(
        title: 'Exchange access',
        message: 'Trading is unavailable',
        retryLabel: 'Retry',
        onExit: () => exits++,
        onRetry: () => retries++,
      ),
    );
    expect(find.text('Trading is unavailable'), findsOneWidget);
    await _guidelines(tester);
    await tester.tap(find.byTooltip('Back'));
    await tester.tap(find.bySemanticsLabel('Retry'));
    expect(exits, 1);
    expect(retries, 1);
  });

  _testPage('dashboard displays resolved balances and fixed money actions', (
    tester,
  ) async {
    var deposits = 0;
    var withdrawals = 0;
    var refreshes = 0;
    var activateDca = false;
    var createOrders = 0;
    await _mount(
      tester,
      Scaffold(
        body: ExchangeDashboardPage(
          depositButton: 'Deposit',
          withdrawButton: 'Withdraw',
          settingsScreenTitle: 'Settings',
          top: const ExchangeDashboardTop(
            balances: ['250.00 CAD'],
            actions: SizedBox.shrink(),
            showChart: false,
            chart: SizedBox.shrink(),
          ),
          announcements: const SizedBox.shrink(),
          cards: [
            ExchangeDashboardToggleTile(
              label: 'Activate Recurring Buy',
              value: false,
              onChanged: (value) => activateDca = value,
            ),
            ExchangeLimitOrdersCard.empty(
              title: 'Limit orders',
              onCreate: () => createOrders++,
            ),
          ],
          onRefresh: () async => refreshes++,
          chartVisible: (_) => false,
          onHideChart: (_) {},
          onDeposit: () => deposits++,
          onWithdraw: () => withdrawals++,
          onExit: _noop,
          onOpenSettings: _noop,
        ),
      ),
    );
    expect(find.text('250.00 CAD'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
    final recurringBuy = find.bySemanticsLabel('Activate Recurring Buy');
    final limitOrders = find.bySemanticsLabel('Limit orders');
    await tester.ensureVisible(recurringBuy);
    await tester.tap(recurringBuy);
    await tester.ensureVisible(limitOrders);
    await tester.tap(limitOrders);
    expect(activateDca, isTrue);
    expect(createOrders, 1);
    final balance = tester.getSemantics(find.byType(ExchangeDashboardTop));
    final refreshActionIds =
        balance.getSemanticsData().customSemanticsActionIds ?? const <int>[];
    expect(
      refreshActionIds.map((id) => CustomSemanticsAction.getAction(id)?.label),
      contains('Refresh'),
    );
    final refreshActionId = refreshActionIds.singleWhere(
      (id) => CustomSemanticsAction.getAction(id)?.label == 'Refresh',
    );
    balance.owner?.performAction(
      balance.id,
      SemanticsAction.customAction,
      refreshActionId,
    );
    expect(refreshes, 1);
    await _guidelines(tester);
    await tester.tap(find.bySemanticsLabel('Deposit'));
    await tester.tap(find.bySemanticsLabel('Withdraw'));
    expect(deposits, 1);
    expect(withdrawals, 1);
  });

  _testPage('default wallets keeps the three host fields in network order', (
    tester,
  ) async {
    var backs = 0;
    await _mount(
      tester,
      ExchangeDefaultWalletsPage(
        title: 'Default wallets',
        onBack: () => backs++,
        editor: const ExchangeDefaultWalletsEditor(
          description: 'Choose a destination',
          bitcoin: Text('Demo cold wallet'),
          lightning: Text('Demo spending wallet'),
          liquid: Text('Demo Liquid wallet'),
        ),
      ),
    );
    double y(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(y('Demo cold wallet'), lessThan(y('Demo spending wallet')));
    expect(y('Demo spending wallet'), lessThan(y('Demo Liquid wallet')));
    await _guidelines(tester);
    await tester.tap(find.byTooltip('Back'));
    expect(backs, 1);
  });

  _testPage('referrals exposes the mission link with a full tap target', (
    tester,
  ) async {
    var opens = 0;
    await _mount(
      tester,
      ExchangeReferralsPage(
        title: 'Referrals',
        joinMissionTitle: 'Join the mission',
        contactSupportMessage: 'Contact support',
        applyToJoinMessage: 'Apply to join',
        missionLink: 'Mission',
        onBack: _noop,
        onMission: () => opens++,
      ),
    );
    await _guidelines(tester);
    await tester.tap(find.bySemanticsLabel('Mission'));
    expect(opens, 1);
  });

  _testPage('settings keeps rows and account actions supplied by the feature', (
    tester,
  ) async {
    var opens = 0;
    await _mount(
      tester,
      ExchangeSettingsPage(
        title: 'Exchange settings',
        onBack: _noop,
        entries: [
          (
            label: 'Account information',
            action: ExchangeSettingsAction.accountInformation,
            onTap: () => opens++,
          ),
        ],
        accountActions: const [
          (
            label: 'Log out',
            action: ExchangeSettingsAction.signOut,
            onTap: _noop,
          ),
        ],
      ),
    );
    expect(find.text('Log out'), findsOneWidget);
    await _guidelines(tester);
    await tester.tap(find.bySemanticsLabel('Account information'));
    expect(opens, 1);
  });

  _testPage('statistics renders a resolved error and delegates retry', (
    tester,
  ) async {
    var retries = 0;
    await _mount(
      tester,
      ExchangeStatisticsPage(
        title: 'Statistics',
        retry: 'Retry',
        noData: 'No statistics',
        error: 'Could not load statistics',
        onBack: _noop,
        onRetry: () => retries++,
        copy: const (
          orderStats: 'Orders',
          buySellRatio: 'Buy/sell ratio',
          buySellRatioDesc: 'Ratio description',
          buyStats: 'Buy',
          volume: 'Volume',
          buyVolumeDesc: 'Buy volume',
          tradeCount: 'Trade count',
          buyTradeCountDesc: 'Buy trades',
          averagePrice: 'Average price',
          buyAvgPriceDesc: 'Average buy price',
          sellStats: 'Sell',
          sellVolumeDesc: 'Sell volume',
          sellTradeCountDesc: 'Sell trades',
          sellAvgPriceDesc: 'Average sell price',
          totalVolume: 'Total volume',
          totalVolumeDesc: 'Total volume description',
          billerStats: 'Billers',
          totalAmount: 'Total amount',
        ),
      ),
    );
    expect(find.text('Could not load statistics'), findsOneWidget);
    expect(find.text('No statistics'), findsNothing);
    await _guidelines(tester);
    await tester.tap(find.bySemanticsLabel('Retry'));
    expect(retries, 1);
  });
}
