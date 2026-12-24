import 'dart:ui' show SemanticsAction;

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _noop() {}

Future<void> _mount(
  WidgetTester tester,
  Widget page, {
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: bullUiLocalizationsDelegates,
      theme: ThemeData(
        extensions: testBullExtensions,
        textTheme: testBullTypography.toTextTheme(),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child ?? const SizedBox.shrink(),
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
  _testPage('limit orders row opens on a full-width tap', (tester) async {
    var opens = 0;
    await _mount(
      tester,
      Scaffold(
        body: ExchangeLimitOrdersRow(
          title: 'Limit orders',
          caption: 'None open',
          onTap: () => opens++,
        ),
      ),
    );
    expect(find.text('None open'), findsOneWidget);
    await _guidelines(tester);
    final row = tester.getRect(find.byType(ExchangeLimitOrdersRow));
    await tester.tapAt(row.centerRight - const Offset(4, 0));
    expect(opens, 1);
    await tester.tap(find.text('Limit orders'));
    expect(opens, 2);
  });

  _testPage('a toggle row is one switch named by its title and caption', (
    tester,
  ) async {
    bool? changed;
    await _mount(
      tester,
      Scaffold(
        body: ExchangeDashboardToggleTile(
          label: 'Auto-buy',
          icon: Icons.bolt,
          caption: 'Buys each time you deposit',
          value: false,
          onChanged: (value) => changed = value,
        ),
      ),
    );
    final node = find.bySemanticsLabel(RegExp('^Auto-buy'));
    expect(
      tester.getSemantics(node),
      isSemantics(
        label: 'Auto-buy\nBuys each time you deposit',
        hasToggledState: true,
        isToggled: false,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        isFocusable: true,
      ),
    );
    await tester.tap(find.text('Auto-buy'));
    expect(changed, isTrue);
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
            icon: Icons.bolt,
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
          copy: (
            headline: 'Get it faster',
            feeRate: 'Fee rate',
            networkFees: 'Network fees',
            confirmationTime: 'Confirmation time',
            explanation: 'The fee is deducted from what you receive.',
            confirm: 'Confirm express withdrawal',
            wait: 'Wait for free withdrawal',
          ),
          feeRate: '5 sat/vB',
          networkFee: '1,250 sats',
          networkFeeFiat: '≈ 1.75 CAD',
          confirmationTime: 'Next block',
          onBack: () => backs++,
          onConfirm: () => confirmations++,
        ),
      );
      expect(find.text('1,250 sats'), findsOneWidget);
      expect(find.text('≈ 1.75 CAD'), findsOneWidget);
      expect(find.text('Get it faster'), findsOneWidget);
      await _guidelines(tester);
      await tester.tap(find.byTooltip('Back'));
      await tester.tap(find.bySemanticsLabel('Wait for free withdrawal'));
      await tester.tap(find.bySemanticsLabel('Confirm express withdrawal'));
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
      ExchangeSettingsPage(
        title: 'Exchange',
        switchTitle: 'Exchange features',
        switchSubtitle: 'Turning this off signs you out',
        signIn: (label: 'Sign in', onPressed: () => signIns++),
        enabled: true,
        onBack: _noop,
        onChanged: (value) => enabled = value,
      ),
    );
    const switchLabel = 'Exchange features\nTurning this off signs you out';
    final toggle = find.bySemanticsLabel(switchLabel);
    expect(
      tester.getSemantics(toggle),
      isSemantics(
        label: switchLabel,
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
        languages: const [(value: 'en', label: 'English')],
        currencies: const [(value: 'CAD', label: 'CAD')],
      ),
    );
    for (final (title, value) in [
      ('Language', 'English'),
      ('Currency', 'CAD'),
    ]) {
      final row = find.bySemanticsLabel(RegExp('^$title\\s+$value\$'));
      expect(row, findsOneWidget);
      expect(
        tester.getSemantics(row).getSemanticsData().flagsCollection.isButton,
        isTrue,
      );
    }
    await tester.tap(find.text('CAD'));
    await tester.pumpAndSettle();
    expect(find.byType(BullPickerSheet<PickerChoice<String>>), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    final toggle = find.bySemanticsLabel(RegExp('^Email alerts'));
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

  for (final inset in [47.0, 59.0]) {
    _testPage('dashboard balance clears the back button at a $inset dp inset', (
      tester,
    ) async {
      tester.view.padding = FakeViewPadding(top: inset);
      addTearDown(tester.view.resetPadding);
      await _mount(
        tester,
        Scaffold(
          body: ExchangeDashboardPage(
            depositButton: 'Deposit',
            withdrawButton: 'Withdraw',
            top: const ExchangeDashboardTop(
              label: 'Exchange balance',
              amount: 250,
              currencyCode: 'CAD',
              actions: SizedBox.shrink(),
            ),
            announcements: const SizedBox.shrink(),
            rows: const [],
            onRefresh: () async {},
            onDeposit: _noop,
            onWithdraw: _noop,
            onExit: _noop,
            onOpenSettings: _noop,
          ),
        ),
      );
      final back = find.byType(BackButton);
      final label = find.text('EXCHANGE BALANCE');
      expect(tester.getSize(back).height, 48);
      expect(
        tester.getTopLeft(label).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(back).dy),
      );
    });
  }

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
          top: const ExchangeDashboardTop(
            label: 'Exchange balance',
            amount: 250,
            currencyCode: 'CAD',
            others: ['EUR 317', '+2'],
            actions: SizedBox.shrink(),
          ),
          announcements: const SizedBox.shrink(),
          rows: [
            ExchangeDashboardToggleTile(
              label: 'Activate Recurring Buy',
              icon: Icons.repeat,
              value: false,
              onChanged: (value) => activateDca = value,
            ),
            ExchangeLimitOrdersRow(
              title: 'Limit orders',
              onTap: () => createOrders++,
            ),
          ],
          onRefresh: () async => refreshes++,
          onDeposit: () => deposits++,
          onWithdraw: () => withdrawals++,
          onExit: _noop,
          onOpenSettings: _noop,
        ),
      ),
    );
    expect(find.text('EXCHANGE BALANCE'), findsOneWidget);
    expect(find.text('250.00'), findsOneWidget);
    expect(find.text('CAD'), findsOneWidget);
    expect(find.text('EUR 317'), findsOneWidget);
    expect(find.text('+2'), findsOneWidget);
    expect(find.byTooltip('Exchange account'), findsOneWidget);
    final recurringBuy = find.bySemanticsLabel('Activate Recurring Buy');
    final limitOrders = find.bySemanticsLabel('Limit orders');
    await tester.ensureVisible(recurringBuy);
    await tester.tap(recurringBuy);
    await tester.ensureVisible(limitOrders);
    await tester.tap(limitOrders);
    expect(activateDca, isTrue);
    expect(createOrders, 1);
    final action = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Refresh'),
    );
    final refresh = find.semantics.byPredicate(
      (node) =>
          node.getSemanticsData().customSemanticsActionIds?.contains(action) ??
          false,
    );
    expect(refresh, findsOne);
    tester.semantics.performAction(
      refresh,
      SemanticsAction.customAction,
      args: action,
    );
    await tester.pumpAndSettle();
    expect(refreshes, 1);
    await _guidelines(tester);
    await tester.tap(find.bySemanticsLabel('Deposit'));
    await tester.tap(find.bySemanticsLabel('Withdraw'));
    expect(deposits, 1);
    expect(withdrawals, 1);
  });

  _testPage('default wallets lists each rail with its address or Add', (
    tester,
  ) async {
    var backs = 0;
    final opened = <String>[];
    await _mount(
      tester,
      ExchangeDefaultWalletsPage(
        title: 'Default wallets',
        onBack: () => backs++,
        editor: ExchangeDefaultWalletsEditor(
          description: 'Choose a destination',
          rows: [
            (
              icon: BullIcons.currencyBitcoin,
              iconColor: null,
              title: 'Bitcoin',
              address: 'tb1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p',
              onTap: () => opened.add('Bitcoin'),
            ),
            (
              icon: BullIcons.waterDrop,
              iconColor: null,
              title: 'Liquid',
              address: null,
              onTap: () => opened.add('Liquid'),
            ),
          ],
        ),
      ),
    );
    expect(find.text('tb1qa7jw…usc2v2p'), findsOneWidget);
    expect(find.text('Not set'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
    double y(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(y('Bitcoin'), lessThan(y('Liquid')));
    await _guidelines(tester);
    await tester.tap(find.text('Add'));
    await tester.tap(find.text('Bitcoin'));
    expect(opened, ['Liquid', 'Bitcoin']);
    await tester.tap(find.byTooltip('Back'));
    expect(backs, 1);
  });

  _testPage('a default wallet edit offers delete, cancel and save', (
    tester,
  ) async {
    final taps = <String>[];
    await _mount(
      tester,
      ExchangeDefaultWalletEditPage(
        title: 'Bitcoin address',
        field: const Text('tb1q-field'),
        problem: 'Not a Bitcoin address',
        cancelLabel: 'Cancel',
        onCancel: () => taps.add('cancel'),
        primary: (
          label: 'Save',
          onPressed: () => taps.add('save'),
          loading: false,
        ),
        delete: (
          label: 'Delete this address',
          onPressed: () => taps.add('delete'),
        ),
        onBack: _noop,
      ),
    );
    expect(find.text('tb1q-field'), findsOneWidget);
    expect(find.text('Not a Bitcoin address'), findsOneWidget);
    await _guidelines(tester);
    await tester.tap(find.text('Delete this address'));
    await tester.tap(find.text('CANCEL'));
    await tester.tap(find.text('SAVE'));
    expect(taps, ['delete', 'cancel', 'save']);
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
        title: 'Exchange',
        switchTitle: 'Exchange features',
        switchSubtitle: 'Turning this off signs you out',
        enabled: true,
        onChanged: (_) {},
        onBack: _noop,
        sections: [
          (
            key: null,
            title: 'Account',
            entries: [
              (
                label: 'Account information',
                subtitle: null,
                icon: Icons.person,
                onTap: () => opens++,
              ),
            ],
          ),
        ],
        accountActions: const Text('Account actions slot'),
      ),
    );
    expect(find.text('Account actions slot'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Account')),
      matchesSemantics(label: 'Account', isHeader: true),
    );
    await _guidelines(tester);
    await tester.tap(find.bySemanticsLabel('Account information'));
    expect(opens, 1);
  });

  _testPage('settings footer remains pinned while the last row scrolls at 2x', (
    tester,
  ) async {
    var logouts = 0;
    await _mount(
      tester,
      ExchangeSettingsPage(
        title: 'Exchange',
        showSwitch: false,
        switchTitle: '',
        switchSubtitle: null,
        enabled: true,
        onChanged: null,
        onBack: _noop,
        logOut: (label: 'Log out', onPressed: () => logouts++),
        profile: const ExchangeSettingsProfile(
          title: 'Maya Finch',
          onTap: _noop,
        ),
        sections: [
          (
            key: null,
            title: 'Account',
            entries: [
              for (var index = 1; index <= 14; index++)
                (
                  label: 'Account row $index',
                  subtitle: 'Details',
                  icon: Icons.account_circle_outlined,
                  onTap: _noop,
                ),
            ],
          ),
        ],
      ),
      textScale: 2,
    );
    expect(find.byType(Switch), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Account')),
      matchesSemantics(label: 'Account', isHeader: true),
    );
    final logout = find.bySemanticsLabel('Log out');
    final footer = tester.getRect(logout);
    final last = find.widgetWithText(BullListRow, 'Account row 14');
    expect(last.hitTestable(), findsNothing);
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    expect(tester.getRect(logout), footer);
    expect(tester.getRect(last).bottom, lessThan(footer.top));
    expect(last.hitTestable(), findsOne);
    await _guidelines(tester);
    await tester.tap(logout);
    expect(logouts, 1);
    expect(tester.takeException(), isNull);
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
          buySellRatioDesc: 'Ratio description',
          buy: 'Buy',
          sell: 'Sell',
          buyVolumeDesc: 'Buy volume',
          sellVolumeDesc: 'Sell volume',
          totalVolume: 'Total volume',
          billerStats: 'Billers',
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
