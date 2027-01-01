import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAcceleratePage,
        ExchangeAppSettingsPage,
        ExchangeAuthPage,
        ExchangeDashboardPage,
        ExchangeDashboardToggleTile,
        ExchangeDashboardTop,
        ExchangeAmountPage,
        ExchangeOrderBalanceChoice,
        ExchangeOrderBalanceRole,
        ExchangeRecurringBuyReviewPage,
        ExchangeDefaultWalletEditPage,
        ExchangeDefaultWalletsEditor,
        ExchangeDefaultWalletsPage,
        ExchangeLimitOrdersRow,
        ExchangeLocalizations,
        ExchangeReferralsPage,
        ExchangeSettingsPage,
        ExchangeSettingsProfile,
        ExchangeStatisticsPage;

import 'dart:ui' show SemanticsAction;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _noop() {}

void _ignoreBalance(String _) {}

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
      localizationsDelegates: const [
        ExchangeLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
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
  final balances = [
    for (final code in ['CAD', 'USD', 'EUR', 'GBP', 'CHF'])
      (
        value: code,
        label: code,
        subtitle: null,
        leading: null,
        dividerBefore: false,
      ),
  ];

  _testPage('an unselected sole balance keeps its picker and hint', (
    tester,
  ) async {
    String? picked;
    await _mount(
      tester,
      Scaffold(
        body: ExchangeOrderBalanceChoice<String>(
          role: ExchangeOrderBalanceRole.payWith,
          value: null,
          choices: balances.take(1).toList(),
          hint: 'Choose a balance',
          segmentWhenFew: true,
          onChanged: (value) => picked = value,
        ),
      ),
    );
    final dropdown = find.byType(BullDropdown<String>);
    final label = find.descendant(
      of: dropdown,
      matching: find.text('PAY WITH'),
    );
    final hint = find.text('Choose a balance');
    expect(dropdown, findsOneWidget);
    expect(tester.getRect(dropdown).contains(tester.getCenter(label)), isTrue);
    expect(
      tester.getBottomLeft(label).dy,
      lessThan(tester.getTopLeft(hint).dy),
    );
    await tester.tap(hint);
    await tester.pumpAndSettle();
    await tester.tap(find.text('CAD'));
    await tester.pumpAndSettle();
    expect(picked, 'CAD');
  });

  _testPage('a busy order retains its selected disabled segments', (
    tester,
  ) async {
    await _mount(
      tester,
      Scaffold(
        body: ExchangeOrderBalanceChoice<String>(
          role: ExchangeOrderBalanceRole.payWith,
          value: 'USD',
          choices: balances.take(2).toList(),
          segmentWhenFew: true,
        ),
      ),
    );
    final finder = find.byType(BullSegmented);
    expect(finder, findsOneWidget);
    final segments = tester.widget<BullSegmented>(finder);
    expect(segments.initialValue, '1');
    expect(segments.disabledItems, segments.items);
    final selected = find.bySemanticsLabel('USD');
    expect(
      tester.getSemantics(selected),
      isSemantics(
        label: 'USD',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        hasSelectedState: true,
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
      ),
    );
    await tester.tap(find.text('CAD'));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(selected), isSemantics(isSelected: true));
    expect(find.byType(BullPickerSheet<String>), findsNothing);
  });

  _testPage('a busy order retains its disabled dropdown for many balances', (
    tester,
  ) async {
    await _mount(
      tester,
      Scaffold(
        body: ExchangeOrderBalanceChoice<String>(
          role: ExchangeOrderBalanceRole.payWith,
          value: 'USD',
          choices: balances,
          segmentWhenFew: true,
        ),
      ),
    );
    final finder = find.byType(BullDropdown<String>);
    expect(finder, findsOneWidget);
    expect(tester.widget<BullDropdown<String>>(finder).onChanged, isNull);
    expect(find.text('USD'), findsOneWidget);
    await tester.tap(find.text('USD'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(BullPickerSheet<String>), findsNothing);
    expect(find.text('CAD'), findsNothing);
  });

  for (final scale in [1.0, 1.3]) {
    _testPage('order summary scrolls above the pinned review at $scale', (
      tester,
    ) async {
      const lastLine = Key('last summary line');
      await _mount(
        tester,
        ExchangeAmountPage(
          title: 'Buy',
          onBack: _noop,
          amount: const SizedBox(height: 200),
          rows: const [
            SizedBox(height: 64, child: Text('Pay with CAD balance')),
            SizedBox(height: 64, child: Text('Send to Secure Bitcoin')),
          ],
          notices: const [
            BullNotice(
              key: lastLine,
              title: 'Order summary',
              body: 'You will buy bitcoin with your CAD balance. Your bitcoin will be sent to your Secure Bitcoin wallet. This final summary line must remain readable.',
            ),
          ],
          actionLabel: 'Review',
          onAction: _noop,
        ),
      );
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -1000),
      );
      await tester.pumpAndSettle();
      final summary = tester.getRect(find.byKey(lastLine));
      final review = tester.getRect(find.byType(BullButton));
      expect(review.top, lessThan(844));
      expect(review.bottom, lessThanOrEqualTo(844));
      expect(
        summary.bottom,
        lessThanOrEqualTo(review.top),
        reason: 'The whole summary must clear the pinned Review button',
      );
      expect(tester.takeException(), isNull);
    });
  }

  _testPage('review values and a single balance stay detail rows', (
    tester,
  ) async {
    await _mount(
      tester,
      Scaffold(
        body: ExchangeOrderBalanceChoice<String>(
          role: ExchangeOrderBalanceRole.payWith,
          value: 'CAD',
          choices: const [
            (
              value: 'CAD',
              label: 'CAD balance',
              subtitle: null,
              leading: null,
              dividerBefore: false,
            ),
          ],
          onChanged: null,
        ),
      ),
    );
    expect(find.byType(BullDropdown<String>), findsNothing);
    expect(find.byType(BullSegmented), findsNothing);
    expect(find.text('CAD balance'), findsOneWidget);

    await _mount(
      tester,
      ExchangeRecurringBuyReviewPage(
        amount: '120.00',
        frequency: 'every week',
        currency: 'CAD',
        destination: 'Secure Bitcoin',
        address: 'tb1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p',
        onBack: _noop,
      ),
    );
    expect(find.byType(BullDropdown<String>), findsNothing);
    expect(find.text('CAD balance'), findsOneWidget);
    expect(find.text('Secure Bitcoin'), findsOneWidget);
    expect(find.byType(BullCopyValue), findsOneWidget);
  });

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
          feeRate: '5',
          networkFee: '1,250',
          networkFeeUnit: 'sats',
          networkFeeFiat: '≈ 1.75 CAD',
          confirmationTime: 'Next block',
          onBack: () => backs++,
          onConfirm: () => confirmations++,
        ),
      );
      expect(find.text('1,250 SATS', findRichText: true), findsOneWidget);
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
        signIn: (label: 'Sign in', onPressed: () => signIns++),
        enabled: true,
        onBack: _noop,
        onChanged: (value) => enabled = value,
      ),
    );
    const switchLabel = 'Exchange features\nShow Exchange on Wallet Home';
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
        language: 'en',
        currency: 'CAD',
        emailEnabled: true,
        hasUnsetValues: true,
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
      ('Preferred Language', 'English'),
      ('Default Currency', 'CAD'),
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
    final toggle = find.bySemanticsLabel(RegExp('^Email Notifications'));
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
        onExit: () => exits++,
        onRetry: () => retries++,
      ),
    );
    expect(find.text('Trading is unavailable.'), findsOneWidget);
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
            top: const ExchangeDashboardTop(
              amount: 250,
              currencyCode: 'CAD',
              onBalance: _ignoreBalance,
              onMore: _noop,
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

  _testPage('dashboard money actions stay on screen over long content', (
    tester,
  ) async {
    var deposits = 0;
    await _mount(
      tester,
      Scaffold(
        body: ExchangeDashboardPage(
          top: const ExchangeDashboardTop(
            amount: 250,
            currencyCode: 'CAD',
            onBalance: _ignoreBalance,
            onMore: _noop,
            actions: SizedBox.shrink(),
          ),
          rows: [
            for (var i = 0; i < 20; i++)
              ExchangeLimitOrdersRow(title: 'Row $i', onTap: _noop),
          ],
          onRefresh: () async {},
          onDeposit: () => deposits++,
          onWithdraw: _noop,
          onExit: _noop,
          onOpenSettings: _noop,
        ),
      ),
    );
    final buttons = find.byType(BullReceiveSendButtons);
    final resting = tester.getRect(buttons);
    expect(resting.bottom, lessThanOrEqualTo(844));
    await tester.tap(find.bySemanticsLabel('Deposit'));
    expect(deposits, 1);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.getRect(buttons), resting);
    // Scrolled to the end, the list keeps its own gap above the bar, which starts 16 dp of padding above the buttons: nothing is covered.
    expect(
      tester.getRect(find.byType(BullListGroup)).bottom,
      lessThanOrEqualTo(resting.top - 16 - BullSpacing.sm),
    );
  });

  _testPage('dashboard displays resolved balances and fixed money actions', (
    tester,
  ) async {
    var deposits = 0;
    var withdrawals = 0;
    var refreshes = 0;
    var activateDca = false;
    var createOrders = 0;
    final balanceTaps = <String>[];
    await _mount(
      tester,
      Scaffold(
        body: ExchangeDashboardPage(
          top: ExchangeDashboardTop(
            amount: 250,
            currencyCode: 'CAD',
            others: const [(currencyCode: 'EUR', amount: 317)],
            moreCount: 2,
            onBalance: balanceTaps.add,
            onMore: () => balanceTaps.add('more'),
            actions: const SizedBox.shrink(),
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
    await tester.tap(find.bySemanticsLabel('EUR balance, 317'));
    await tester.tap(find.bySemanticsLabel('Show all balances, 2 more'));
    expect(balanceTaps, ['EUR', 'more']);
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
        onBack: () => backs++,
        editor: ExchangeDefaultWalletsEditor(
          showDescription: true,
          rows: [
            (
              title: 'Bitcoin',
              address: 'tb1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p',
              onTap: () => opened.add('Bitcoin'),
            ),
            (title: 'Liquid', address: null, onTap: () => opened.add('Liquid')),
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
      ExchangeReferralsPage(onBack: _noop, onMission: () => opens++),
    );
    await _guidelines(tester);
    await tester.tap(find.bySemanticsLabel('bullbitcoin.com/mission'));
    expect(opens, 1);
  });

  _testPage('settings keeps rows and account actions supplied by the feature', (
    tester,
  ) async {
    var opens = 0;
    await _mount(
      tester,
      ExchangeSettingsPage(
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
        showSwitch: false,
        enabled: true,
        onChanged: null,
        onBack: _noop,
        logOut: (label: 'Log out', onPressed: () => logouts++),
        profile: const ExchangeSettingsProfile(
          name: 'Maya Finch',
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
        error: 'Could not load statistics',
        onBack: _noop,
        onRetry: () => retries++,
      ),
    );
    expect(find.text('Could not load statistics'), findsOneWidget);
    expect(find.text('No statistics available'), findsNothing);
    await _guidelines(tester);
    await tester.tap(find.bySemanticsLabel('Retry'));
    expect(retries, 1);
  });

  _testPage(
    'sell balance choice shows selected wallet rail in collapsed caption and semantics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      Widget choice(String value) => ExchangeOrderBalanceChoice<String>(
        role: ExchangeOrderBalanceRole.from,
        value: value,
        choices: const [
          (
            value: 'btc',
            label: 'Secure Bitcoin',
            subtitle: 'Bitcoin on-chain',
            leading: null,
            dividerBefore: false,
          ),
          (
            value: 'lbtc',
            label: 'Instant payments',
            subtitle: 'Liquid network',
            leading: null,
            dividerBefore: false,
          ),
        ],
        onChanged: (_) {},
      );

      await _mount(tester, choice('btc'));
      expect(find.text('FROM · BITCOIN ON-CHAIN'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Bitcoin on-chain', caseSensitive: false)),
        findsOneWidget,
      );

      await _mount(tester, choice('lbtc'));
      expect(find.text('FROM · LIQUID NETWORK'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Liquid network', caseSensitive: false)),
        findsOneWidget,
      );
      semantics.dispose();
    },
  );
}
