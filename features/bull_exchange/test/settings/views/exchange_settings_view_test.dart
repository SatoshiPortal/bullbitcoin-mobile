import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/testing.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullSettingsEntryItem, BullThemeX, BullTypographyX;
import 'package:bull_ui/pages.dart' show ExchangeSettingsAction;
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _screen({
  required bool websiteOnly,
  required List<bool> actions,
  bool hasAccount = false,
}) => MaterialApp(
  theme: AppTheme.themeData(AppThemeType.light),
  locale: const Locale('en'),
  localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
  supportedLocales: ExchangeLocalizations.supportedLocales,
  home: ExchangeSettingsView(
    websiteOnly: websiteOnly,
    onOpenRecipients: () {},
    onOpenTransactions: () {},
    onOpenDefaultWallets: () {},
    onOpenExchange: () {},
    isLoggedIn: () => true,
    sessionChanges: () => const Stream.empty(),
    title: (_) => 'Exchange settings',
    signedOutMessage: (_) => '',
    buildAccountActions: (showDeleteAccount, builder) {
      actions.add(showDeleteAccount);
      return builder(
        hasAccount
            ? [
                (
                  action: ExchangeSettingsAction.signOut,
                  label: 'Log Out',
                  onTap: () {},
                ),
              ]
            : null,
      );
    },
  ),
);

void main() {
  testWidgets('signed-in settings keeps the atlas row order and style', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _screen(websiteOnly: false, actions: [], hasAccount: true),
    );
    final rows = find.byType(BullSettingsEntryItem);
    expect(
      tester.widgetList<BullSettingsEntryItem>(rows).map((row) => row.title),
      [
        'Account Information',
        'Security Settings',
        'Recipients',
        'Transactions',
        'Default Bitcoin Wallets',
        'App Settings',
        'Secure File Upload',
        'Statistics',
        'Referrals',
        'Log Out',
      ],
    );
    for (final label in ['Account Information', 'Log Out']) {
      final row = find.widgetWithText(BullSettingsEntryItem, label);
      await tester.ensureVisible(row);
      final context = tester.element(row);
      expect(tester.getTopLeft(row).dx, 16);
      expect(tester.getSize(row).width, 358);
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
      expect(
        tester.widget<Text>(find.text(label)).style,
        context.bullType.body.copyWith(
          color: context.bull.onSurface,
          fontWeight: FontWeight.w600,
        ),
      );
    }
  });

  // The screen gets the one predicate's answer; the platform it runs on
  // (Linux here) must not matter.
  for (final (platform, superuser) in [
    (ExchangePlatform.other, false),
    (ExchangePlatform.other, true),
    (ExchangePlatform.ios, true),
  ]) {
    testWidgets('$platform superuser=$superuser shows the account entries', (
      tester,
    ) async {
      final actions = <bool>[];
      await tester.pumpWidget(
        _screen(
          websiteOnly: platform.websiteOnly(isSuperuser: superuser),
          actions: actions,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Account Information'), findsOneWidget);
      expect(find.text('Referrals'), findsOneWidget);
      expect(actions.last, isFalse);
    });
  }

  testWidgets('iOS without superuser shows only the account actions', (
    tester,
  ) async {
    final actions = <bool>[];
    await tester.pumpWidget(
      _screen(
        websiteOnly: ExchangePlatform.ios.websiteOnly(isSuperuser: false),
        actions: actions,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Account Information'), findsNothing);
    expect(find.text('Referrals'), findsNothing);
    expect(actions.last, isTrue);
  });
}
