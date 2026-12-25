import 'package:bb_mobile/overview_router.dart';
import 'package:bb_mobile/locator.dart';
import 'package:overview/overview.dart';
import 'package:overview/routes.dart';
import 'package:send/send.dart' show Consolidation;
import 'package:mocktail/mocktail.dart';

import '../overview/support/overview_home_harness.dart';

import 'package:bb_mobile/localizations.dart';
import 'package:bb_mobile/router.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:bull_exchange/bull_exchange.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/setup.dart' show ExchangeAccessLifecycle;
import 'package:exchange/testing.dart' show exchangeForTesting;
import 'package:shortcuts/shortcuts.dart';
import 'package:shortcuts/setup.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullBottomSheet,
        BullSheetContent,
        BullTopBar,
        bullUiLocalizationsDelegate;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network/network.dart' show NoDefaultWalletFailure;
import 'package:network/testing.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:settings/settings.dart';
import 'package:settings/testing.dart' show settingsTestLocalizationsDelegates;

GoRoute _marker(String route) => GoRoute(
  name: route,
  path: route,
  builder: (_, _) => throw StateError('Unexpected build of $route'),
);

Iterable<(String?, String)> _registeredRoutes(
  Iterable<RouteBase> routes,
) sync* {
  for (final route in routes) {
    if (route is GoRoute) yield (route.name, route.path);
    yield* _registeredRoutes(route.routes);
  }
}

final class _Storage implements ShortcutsStorage {
  final reads = <String>[];

  @override
  Future<String?> read(String key) async {
    reads.add(key);
    return null;
  }

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> remove(String key) async {}
}

class _Consolidation extends Mock implements Consolidation {}

class _ShortcutAccess extends Mock implements ExchangeAccessLifecycle {}

class _LockedSettings extends Fake implements Settings {
  @override
  bool get isSuperuser => false;
}

void main() {
  testWidgets('a disabled Exchange cannot open its own shortcuts editor', (
    tester,
  ) async {
    final access = _ShortcutAccess();
    when(() => access.current).thenReturn(const ExchangeAccessDisabled());
    locator.pushNewScope();
    locator.registerSingleton<Exchange>(exchangeForTesting(access: access));
    addTearDown(locator.popScope);
    final shortcuts = createShortcutsCubit(
      storage: _Storage(),
      warning: (_) {},
      exchangeVisible: Stream.value(false),
    );
    final exchangeShortcuts = createShortcutsCubit(
      storage: _Storage(),
      warning: (_) {},
      exchangeVisible: Stream.value(true),
      surface: ShortcutsSurface.exchange,
    );
    addTearDown(shortcuts.close);
    addTearDown(exchangeShortcuts.close);
    final router = GoRouter(
      initialLocation: '/settings/exchange-quick-actions',
      routes: [
        GoRoute(
          path: '/settings',
          builder: (_, _) => const Scaffold(),
          routes: AppRouter.settingsChildren(
            shortcuts: () => shortcuts,
            exchangeShortcuts: () => exchangeShortcuts,
            exchangeSettingsRoutes: [],
            swapRecoveryRoutes: [],
            accessRoutes: [],
            backupRoutes: [],
            walletRoutes: [],
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.themeData(AppThemeType.light),
        locale: const Locale('en'),
        localizationsDelegates: const [
          ShortcutsLocalizations.delegate,
          bullUiLocalizationsDelegate,
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ShortcutsCustomizationView>(
            find.byType(ShortcutsCustomizationView),
          )
          .cubit,
      same(shortcuts),
    );
    expect(find.text('On Exchange'), findsNothing);
    expect(find.byKey(const ValueKey('exchange')), findsNothing);

    when(() => access.current)
        .thenReturn(const ExchangeAccessSignedOut(ExchangeEnvironment.mainnet));
    router.go('/settings/exchange-quick-actions');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ShortcutsCustomizationView>(
            find.byType(ShortcutsCustomizationView),
          )
          .cubit,
      same(exchangeShortcuts),
    );
  });

  testWidgets('direct Danger Zone navigation redirects a locked user', (
    tester,
  ) async {
    final hub = SettingsFeature.mount(
      menuOf: (_) => (entries: [], appVersion: null),
      settings: _LockedSettings.new,
      status: networkStatusForTest(
        () async => const Err(NoDefaultWalletFailure()),
      ),
      childRoutes: [],
    );
    final router = GoRouter(
      initialLocation: '/settings/experimental-settings',
      routes: [hub.route],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: settingsTestLocalizationsDelegates,
      ),
    );
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/settings');
    expect(find.text('SETTINGS'), findsOneWidget);
    expect(find.text('DANGER ZONE'), findsNothing);
  });

  for (final optional in [false, true]) {
    test(
      'Settings preserves the real route composition (options: $optional)',
      () {
        final exchange = BullExchangeFeature.mount(
          exchange: () => throw StateError('Exchange resolved during mount'),
          preferences: () =>
              throw StateError('Preferences resolved during mount'),
          isSuperuser: (_) =>
              throw StateError('Platform resolved during mount'),
          homePath: '/',
          onExit: AppRouter.exitExchange,
          shortcuts: (_) => const SizedBox.shrink(),
          settings: optional
              ? AppRouter.exchangeSettingsHost
              : ExchangeSettingsHost(
                  networkOf: (_) => null,
                  isSuperuser: (_) => false,
                  onOpenRecipients: (_) async {},
                  onOpenTransactions: (_) async {},
                ),
        );
        final children = AppRouter.settingsChildren(
          exchangeShortcuts: () =>
              fail('Unexpected Exchange Quick Actions resolution'),
          shortcuts: () =>
              throw StateError('Quick Actions resolved during mount'),
          exchangeSettingsRoutes: exchange.settingsRoutes,
          swapRecoveryRoutes: [
            GoRoute(
              path: 'swap-restore',
              name: 'swapRestore',
              builder: (_, _) => const SizedBox(),
            ),
            GoRoute(
              path: 'swap-rescue',
              name: 'swapRescue',
              builder: (_, _) => const SizedBox(),
            ),
          ],
          autoswapSettingsRoute: optional ? _marker('autoswap') : null,
          accessRoutes: [_marker('access')],
          backupRoutes: [_marker('backup')],
          walletRoutes: [_marker('walletDetail')],
          addressRoutes: optional ? [_marker('address')] : [],
          seedViewRoute: optional ? _marker('seed') : null,
        );
        final hub = SettingsFeature.mount(
          settings: () => throw StateError('Settings resolved during mount'),
          exchange: () =>
              throw StateError('Menu Exchange resolved during mount'),
          status: networkStatusForTest(
            () async => const Err(NoDefaultWalletFailure()),
          ),
          childRoutes: children,
        );
        expect((hub.route.name, hub.route.path), ('settings', '/settings'));
        expect(
          _registeredRoutes(hub.route.routes),
          containsAll(
            SettingsRoute.values.map((route) => (route.routeName, route.path)),
          ),
        );
        expect(
          hub.route.routes.cast<GoRoute>().map(
            (route) => (route.name, route.path),
          ),
          [
            ('search', 'search'),
            ('walletSettings', 'bitcoin-settings'),
            ('payjoinSettings', 'payjoin-settings'),
            ('payjoinAdvancedSettings', 'payjoin-advanced-settings'),
            ('appSettings', 'app-settings'),
            ('about', 'about'),
            ('experimental', 'experimental-settings'),
            ('quickActions', 'quick-actions'),
            ('exchangeQuickActions', 'exchange-quick-actions'),
            if (optional) ('defaultWallets', 'exchange-bitcoin-wallets'),
            ('exchangeAccess', 'exchange-access'),
            ('home', 'exchange-settings'),
            ('account', 'exchange-account'),
            ('security', 'exchange-security'),
            ('referrals', 'exchange-referrals'),
            ('accountInfo', 'exchange-account-info'),
            ('preferences', 'exchange-app-settings'),
            ('secureFileUpload', 'secure-file-upload'),
            ('statistics', 'exchange-statistics'),
            ('swapRestore', 'swap-restore'),
            ('swapRescue', 'swap-rescue'),
            if (optional) ('autoswap', 'autoswap'),
            ('access', 'access'),
            ('backup', 'backup'),
            ('walletDetail', 'walletDetail'),
            if (optional) ('address', 'address'),
            ('logs', 'logs'),
            if (optional) ('seed', 'seed'),
          ],
        );
      },
    );
  }

  testWidgets('Wallet customization opens the real route with the same cubit', (
    tester,
  ) async {
    final storage = _Storage();
    final owner = ShortcutsFeature.mount(
      storage: storage,
      warning: (_) {},
      isIOS: false,
      exchangeVisible: () => Stream.value(false),
      exchangeEntry: () => const Stream.empty(),
    );
    addTearDown(owner.close);
    var resolutions = 0;
    final children = AppRouter.settingsChildren(
      exchangeShortcuts: () =>
          fail('Unexpected Exchange Quick Actions resolution'),
      shortcuts: () {
        resolutions++;
        return owner.shortcuts;
      },
      exchangeSettingsRoutes: [],
      swapRecoveryRoutes: [],
      accessRoutes: [],
      backupRoutes: [],
      walletRoutes: [],
    );
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SizedBox()),
        ShellRoute(
          builder: (_, _, child) => Scaffold(body: child),
          routes: [
            OverviewRouter.walletHomeRoute(
              arkHost: null,
              shortcuts: () => owner.shortcuts,
              onShortcut: (_, _) {},
              onCustomizeShortcuts: AppRouter.customizeShortcuts,
              watchUnreadSupportMessages: (_) => 0,
              announcements: () => const SizedBox.shrink(),
              networkWalletProvisioning: () =>
                  throw StateError('Wallet setup not expected'),
            ),
          ],
        ),
        GoRoute(
          path: '/settings',
          builder: (_, _) => const SizedBox(),
          routes: children,
        ),
      ],
    );
    addTearDown(router.dispose);
    expect(storage.reads, isEmpty);
    await tester.runAsync(owner.preload);
    final actions = owner.shortcuts;
    expect(actions.state.initialized, isTrue);
    expect(storage.reads, ['quick_actions']);
    final homeHarness = OverviewHomeHarness();
    homeHarness.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('settings-wallet', isDefault: true, balanceSat: 1234),
      ]),
    );
    homeHarness.amountPreferences.publish((
      bitcoinUnit: BitcoinUnit.sats,
      currencyCode: 'CAD',
      hideAmounts: false,
    ));
    locator.pushNewScope();
    locator.registerSingleton<OverviewHomeController>(homeHarness.controller);
    addTearDown(() async {
      await locator.popScope();
      await homeHarness.close();
    });
    const display = (
      bitcoinUnit: BitcoinUnit.sats,
      currencyCode: 'CAD',
      hideAmounts: false,
    );
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          RepositoryProvider<Consolidation>.value(value: _Consolidation()),
          BitcoinPriceFixture.prices(
            amountDisplay: display,
            currency: 'CAD',
            bitcoinPrice: 100000,
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: const [
            ShortcutsLocalizations.delegate,
            bullUiLocalizationsDelegate,
            ...appLocalizationsDelegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          theme: AppTheme.themeData(AppThemeType.light),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(resolutions, 0);
    router.goNamed(WalletRoute.walletHome.name);
    await tester.pumpAndSettle();
    final home = tester.widget<WalletShortcuts>(find.byType(WalletShortcuts));
    expect(home.shortcuts, same(actions));
    await tester.longPress(find.text('Swap'));
    await tester.pumpAndSettle();
    final screen = tester.widget<ShortcutsCustomizationView>(
      find.byType(ShortcutsCustomizationView),
    );
    expect(screen.cubit, same(actions));
    expect(resolutions, greaterThanOrEqualTo(1));
    expect(find.byType(BullBottomSheet), findsOneWidget);
    expect(find.byType(BullSheetContent), findsOneWidget);
    expect(find.byType(BullTopBar), findsNothing);
    expect(
      ModalRoute.of(tester.element(find.byType(ShortcutsCustomizationView))),
      isA<ModalBottomSheetRoute<void>>(),
    );
    expect(
      GoRouterState.of(tester.element(find.byType(ShortcutsCustomizationView)))
          .uri
          .path,
      '/settings/quick-actions',
    );
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(ShortcutsCustomizationView), findsNothing);
    expect(find.text('Swap'), findsOneWidget);
    expect(storage.reads, ['quick_actions']);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
