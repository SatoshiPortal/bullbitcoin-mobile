import 'package:bull_exchange/bull_exchange.dart';
import 'package:preferences/preferences.dart';
import 'package:bull_exchange/testing.dart';
import 'package:bb_mobile/router.dart';
import 'package:bb_mobile/locator.dart';
import 'package:overview/routes.dart';
import 'package:bull_ui/bull_ui.dart' show BullSwitch;
import 'package:primitives/primitives.dart' show BitcoinUnit, Err, Ok;
import 'package:transactions/routes.dart' show TransactionsRoute;
import 'package:webview_flutter/webview_flutter.dart' show WebViewWidget;
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:exchange/setup.dart'
    show ExchangeAccessLifecycle, ExchangeBasicAuthStore;
import 'package:exchange/testing.dart' show exchangeForTesting;
import 'package:exchange/exchange.dart';
import 'package:settings/testing.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'fake_webview_platform.dart';

const _testSession = ExchangeSession(
  environment: ExchangeEnvironment.mainnet,
  epoch: 1,
  sessionId: 'test',
);

class _Exchange extends Mock implements ExchangeAccessLifecycle {}

class _BasicAuth extends Mock implements ExchangeBasicAuthStore {}

class _Settings extends MockCubit<SettingsState> implements SettingsCubit {}

class _ExchangeBloc extends MockBloc<ExchangeEvent, ExchangeState>
    implements ExchangeBloc {}

List<RouteBase> _mountSettings(Exchange exchange) => BullExchangeFeature.mount(
  exchange: () => exchange,
  preferences: () => fail('No Preferences read needed on this route'),
  isSuperuser: (_) => false,
  homePath: WalletRoute.walletHome.path,
  onExit: AppRouter.exitExchange,
  shortcuts: (_) => const SizedBox.shrink(),
  announcements: (_) => const SizedBox.shrink(),
  settings: AppRouter.exchangeSettingsHost,
).settingsRoutes;

SettingsState _settingsState(Environment environment) => SettingsState(
  storedSettings: SettingsEntity(
    environment: environment,
    bitcoinUnit: BitcoinUnit.sats,
    currencyCode: 'USD',
    isSuperuser: true,
  ),
);

void main() {
  // BullTopBar renders titles in uppercase but preserves their semantic casing.
  Finder barTitle(String text) => find.text(text.toUpperCase());

  testWidgets('sign-in from manage access returns to the same route', (
    tester,
  ) async {
    final exchange = _Exchange();
    final settings = _Settings();
    when(() => exchange.current)
        .thenReturn(const ExchangeAccessSignedOut(ExchangeEnvironment.mainnet));
    when(exchange.watch).thenAnswer((_) => const Stream.empty());
    when(() => settings.state).thenReturn(_settingsState(Environment.mainnet));
    locator.registerSingleton<Exchange>(exchangeForTesting(access: exchange));
    addTearDown(() => locator.unregister<Exchange>());
    final manage =
        BullExchangeFeature.mount(
          exchange: () => locator<Exchange>(),
          preferences: () => throw StateError('Unexpected preferences'),
          isSuperuser: (_) => false,
          homePath: '/home',
          onExit: (_) {},
          shortcuts: (_) => const SizedBox.shrink(),
          announcements: (_) => const SizedBox.shrink(),
          settings: AppRouter.exchangeSettingsHost,
        ).settingsRoutes.whereType<GoRoute>().singleWhere(
          (route) => route.name == ExchangeAccessSettingsNavigation.name,
        );
    final router = GoRouter(
      initialLocation: '/manage',
      routes: [
        GoRoute(path: '/manage', builder: manage.builder),
        GoRoute(
          path: '/auth',
          name: BullExchangeNavigation.authName,
          builder: (context, state) {
            expect(state.uri.queryParameters['from'], 'settings');
            return Scaffold(
              body: TextButton(
                onPressed: () => context.pop(),
                child: const Text('Return'),
              ),
            );
          },
        ),
      ],
    );
    await tester.pumpWidget(
      BlocProvider<SettingsCubit>.value(
        value: settings,
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.themeData(AppThemeType.light),
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Navigator).first);
    final signIn = ExchangeLocalizations.of(context).exchangeAccessSignIn
        .toUpperCase();
    await tester.tap(find.text(signIn));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Return'));
    await tester.pumpAndSettle();
    expect(find.text(signIn), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    await settings.close();
  });

  testWidgets('all Exchange settings routes open the same signed-in screen', (
    tester,
  ) async {
    final exchange = _Exchange();
    final settings = _Settings();
    final exchangeCubit = _ExchangeBloc();
    when(() => exchangeCubit.state)
        .thenReturn(const ExchangeLoading(_testSession));
    when(() => settings.state).thenReturn(
      const SettingsState(
        storedSettings: SettingsEntity(
          environment: Environment.mainnet,
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'USD',
          isSuperuser: true,
        ),
      ),
    );
    when(() => exchange.current)
        .thenReturn(const ExchangeAccessSignedIn(_testSession));
    when(exchange.watch).thenAnswer((_) => const Stream.empty());
    locator.registerSingleton<Exchange>(
      exchangeForTesting(
        access: exchange,
        getUserSummary: (_) async =>
            const Err(ExchangeNotAuthenticatedFailure()),
      ),
    );
    addTearDown(() => locator.unregister<Exchange>());
    final settingsRoutes = AppRouter.settingsChildren(
      shortcuts: () => fail('Unexpected Quick Actions resolution'),
      swapRecoveryRoutes: const [],
      accessRoutes: const [],
      addressRoutes: const [],
      exchangeSettingsRoutes: BullExchangeFeature.mount(
        exchange: () => locator<Exchange>(),
        preferences: () => throw StateError('Unexpected preferences'),
        isSuperuser: (_) => false,
        homePath: '/home',
        onExit: (_) {},
        shortcuts: (_) => const SizedBox.shrink(),
        announcements: (_) => const SizedBox.shrink(),
        settings: AppRouter.exchangeSettingsHost,
      ).settingsRoutes,
      backupRoutes: const [],
      walletRoutes: const [],
    );
    final manage = settingsRoutes.whereType<GoRoute>().singleWhere(
      (route) => route.name == ExchangeAccessSettingsNavigation.name,
    );
    final account = settingsRoutes.whereType<GoRoute>().singleWhere(
      (route) => route.name == ExchangeSettingsRoute.home.name,
    );
    final dashboardAccount = settingsRoutes.whereType<GoRoute>().singleWhere(
      (route) => route.name == ExchangeSettingsRoute.account.name,
    );
    final router = GoRouter(
      initialLocation: '/manage',
      routes: [
        GoRoute(
          path: '/manage',
          name: ExchangeAccessSettingsNavigation.name,
          builder: manage.builder,
        ),
        GoRoute(
          path: '/account',
          name: ExchangeSettingsRoute.home.name,
          builder: account.builder,
        ),
        GoRoute(
          path: '/exchange-account',
          name: ExchangeSettingsRoute.account.name,
          builder: dashboardAccount.builder,
        ),
        GoRoute(
          path: '/exchange',
          name: BullExchangeNavigation.dashboardName,
          builder: (_, _) => const Scaffold(body: Text('Exchange dashboard')),
        ),
        GoRoute(
          path: '/security',
          name: ExchangeSettingsRoute.security.name,
          builder: (_, _) => const Scaffold(body: Text('Security destination')),
        ),
      ],
    );
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<SettingsCubit>.value(value: settings),
          BlocProvider<ExchangeBloc>.value(value: exchangeCubit),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.themeData(AppThemeType.light),
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final loc = ExchangeLocalizations.of(
      tester.element(find.byType(ExchangeSettingsView)),
    );
    final security = find.text(loc.exchangeSettingsSecuritySettingsTitle);
    for (final name in [
      ExchangeAccessSettingsNavigation.name,
      ExchangeSettingsRoute.home.name,
      ExchangeSettingsRoute.account.name,
    ]) {
      router.goNamed(name);
      await tester.pumpAndSettle();
      expect(barTitle(loc.exchangeSettingsTitle), findsOneWidget);
      await tester.tap(security);
      await tester.pumpAndSettle();
      expect(find.text('Security destination'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    await settings.close();
    await exchangeCubit.close();
  });
  testWidgets('route rebuild retains one owned cubit and closes it on exit', (
    tester,
  ) async {
    final exchange = _Exchange();
    final settings = _Settings();
    when(() => settings.state).thenReturn(_settingsState(Environment.mainnet));
    when(() => exchange.current).thenReturn(const ExchangeAccessDisabled());
    var listens = 0;
    var cancels = 0;
    final changes = StreamController<ExchangeAccess>.broadcast(
      onListen: () => listens++,
      onCancel: () => cancels++,
    );
    when(exchange.watch).thenAnswer((_) => changes.stream);
    locator.registerSingleton<Exchange>(exchangeForTesting(access: exchange));
    addTearDown(() => locator.unregister<Exchange>());
    final route =
        BullExchangeFeature.mount(
          exchange: () => locator<Exchange>(),
          preferences: () => throw StateError('Unexpected preferences'),
          isSuperuser: (_) => false,
          homePath: '/home',
          onExit: (_) {},
          shortcuts: (_) => const SizedBox.shrink(),
          announcements: (_) => const SizedBox.shrink(),
          settings: AppRouter.exchangeSettingsHost,
        ).settingsRoutes.whereType<GoRoute>().singleWhere(
          (route) => route.name == ExchangeAccessSettingsNavigation.name,
        );
    final routeBuilder = route.builder;
    expect(routeBuilder, isNotNull);
    if (routeBuilder == null) throw StateError('Manage access needs a builder');
    final refresh = ValueNotifier(0);
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: Text('Home')),
        ),
        GoRoute(
          path: '/manage',
          builder: (context, state) => ValueListenableBuilder<int>(
            valueListenable: refresh,
            builder: (context, _, _) => routeBuilder(context, state),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      BlocProvider<SettingsCubit>.value(
        value: settings,
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.themeData(AppThemeType.light),
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    router.push('/manage');
    await tester.pumpAndSettle();
    expect(listens, 1);
    refresh.value++;
    await tester.pumpAndSettle();
    expect(listens, 1);
    expect(cancels, 0);
    router.pop();
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
    });
    expect(cancels, 1);
    await changes.close();
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    refresh.dispose();
    await settings.close();
  });

  for (final (environment, password, answer) in [
    (Environment.regtest, 'secret', 'reg:secret'),
    (Environment.regtest, null, null),
    (Environment.mainnet, 'secret', null),
  ]) {
    testWidgets('security gives the regtest login on $environment with '
        'password $password: $answer', (tester) async {
      final previous = WebViewPlatform.instance;
      WebViewPlatform.instance = FakeWebViewPlatform();
      addTearDown(() {
        if (previous != null) WebViewPlatform.instance = previous;
        FakeWebViewPlatform.lastController = null;
        FakeWebViewPlatform.lastNavigationDelegate = null;
      });
      final settings = _Settings();
      when(() => settings.state).thenReturn(_settingsState(environment));
      final login = _BasicAuth();
      when(login.read)
          .thenAnswer((_) async => Ok((username: 'reg', password: password)));
      final router = GoRouter(
        initialLocation: '/settings/exchange-security',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (_, _) => const SizedBox.shrink(),
            routes: _mountSettings(exchangeForTesting(regtestBasicAuth: login)),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        BlocProvider<SettingsCubit>.value(
          value: settings,
          child: MaterialApp.router(
            routerConfig: router,
            theme: AppTheme.themeData(AppThemeType.light),
            locale: const Locale('en'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pump();

      final answers = <String?>[];
      Future<void> ask(String host) async {
        FakeWebViewPlatform.lastNavigationDelegate?.httpAuthRequestCallback
            ?.call(
              HttpAuthRequest(
                host: host,
                realm: 'regtest',
                onProceed: (login) =>
                    answers.add('${login.user}:${login.password}'),
                onCancel: () => answers.add(null),
              ),
            );
        await tester.pump();
      }

      const wrongLogin =
          'Wrong or missing regtest login. Enter it in Settings > Danger Zone > '
          'Regtest credentials.';
      await ask('accounts.bullbitcoin.com');
      expect(answers, [null]);
      expect(find.text(wrongLogin), findsNothing);

      await ask('accounts.regtest.bull-wallet.com');
      expect(answers.last, answer);
      final missing = environment == Environment.regtest && password == null;
      expect(find.text(wrongLogin), missing ? findsOneWidget : findsNothing);

      if (answer != null) {
        for (var i = 0; i < 3; i++) {
          await ask('accounts.regtest.bull-wallet.com');
        }
        expect(answers.last, isNull);
        expect(find.text(wrongLogin), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await settings.close();
    });
  }

  testWidgets('security uses the live Settings environment and its real URL', (
    tester,
  ) async {
    final previous = WebViewPlatform.instance;
    WebViewPlatform.instance = FakeWebViewPlatform();
    addTearDown(() {
      if (previous != null) WebViewPlatform.instance = previous;
      FakeWebViewPlatform.lastController = null;
      FakeWebViewPlatform.lastNavigationDelegate = null;
    });
    final settings = _Settings();
    final changes = StreamController<SettingsState>();
    whenListen(
      settings,
      changes.stream,
      initialState: _settingsState(Environment.mainnet),
    );
    final router = GoRouter(
      initialLocation: '/settings/exchange-security',
      routes: [
        GoRoute(
          path: '/settings',
          builder: (_, _) => const SizedBox.shrink(),
          routes: _mountSettings(exchangeForTesting()),
        ),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(changes.close);
    await tester.pumpWidget(
      BlocProvider<SettingsCubit>.value(
        value: settings,
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.themeData(AppThemeType.light),
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    // The page shows progress until its load ends.
    Future<void> finishLoad() async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      FakeWebViewPlatform.lastNavigationDelegate?.pageFinishedCallback?.call(
        '',
      );
      await tester.pumpAndSettle();
    }

    await finishLoad();
    // The page opens on the web settings, and a change of environment while it
    // is open loads the other one.
    for (final (state, expected) in [
      (
        _settingsState(Environment.mainnet),
        'https://accounts.bullbitcoin.com/settings',
      ),
      (
        _settingsState(Environment.testnet),
        'https://accounts05.bullbitcoin.dev/settings',
      ),
      (
        _settingsState(Environment.regtest),
        'https://accounts.regtest.bull-wallet.com/settings',
      ),
      (const SettingsState(), null),
    ]) {
      changes.add(state);
      await finishLoad();
      expect(
        expected == null
            ? null
            : FakeWebViewPlatform.lastController?.loadedUri?.toString(),
        expected,
      );
      expect(
        find.byType(WebViewWidget),
        expected == null ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('This feature is unavailable on the selected network.'),
        expected == null ? findsOneWidget : findsNothing,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await settings.close();
  });

  testWidgets('Pay and history push; turn-off stays in settings', (
    tester,
  ) async {
    final lifecycle = _Exchange();
    final settings = _Settings();
    final exchangeBloc = _ExchangeBloc();
    when(() => settings.state).thenReturn(_settingsState(Environment.mainnet));
    when(() => exchangeBloc.state)
        .thenReturn(const ExchangeLoading(_testSession));
    ExchangeAccess current = const ExchangeAccessSignedIn(_testSession);
    final changes = StreamController<ExchangeAccess>.broadcast();
    addTearDown(changes.close);
    when(() => lifecycle.current).thenAnswer((_) => current);
    when(lifecycle.watch).thenAnswer((_) => changes.stream);
    when(lifecycle.disableAccess).thenAnswer((_) async {
      current = const ExchangeAccessDisabled();
      return const Ok(null);
    });
    final exchange = exchangeForTesting(
      access: lifecycle,
      getUserSummary: (_) async => const Err(ExchangeNotAuthenticatedFailure()),
    );
    final router = GoRouter(
      initialLocation: WalletRoute.walletHome.path,
      routes: [
        GoRoute(
          path: WalletRoute.walletHome.path,
          name: WalletRoute.walletHome.name,
          builder: (_, _) => const Scaffold(body: Text('Wallet destination')),
        ),
        GoRoute(
          path: '/settings',
          builder: (_, _) => const SizedBox.shrink(),
          routes: _mountSettings(exchange),
        ),
        GoRoute(
          path: PayRoute.pay.path,
          name: PayRoute.pay.name,
          builder: (_, _) => const Scaffold(body: Text('Pay destination')),
        ),
        GoRoute(
          path: TransactionsRoute.exchangeTransactions.path,
          name: TransactionsRoute.exchangeTransactions.name,
          builder: (_, _) =>
              const Scaffold(body: Text('Exchange history destination')),
        ),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(settings.close);
    addTearDown(exchangeBloc.close);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<SettingsCubit>.value(value: settings),
          BlocProvider<ExchangeBloc>.value(value: exchangeBloc),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.themeData(AppThemeType.light),
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    router.pushNamed<void>(ExchangeSettingsRoute.home.name);
    await tester.pumpAndSettle();
    final loc = ExchangeLocalizations.of(
      tester.element(find.byType(ExchangeSettingsView)),
    );
    for (final (label, destination) in [
      (loc.exchangeSettingsRecipientsTitle, 'Pay destination'),
      (loc.exchangeSettingsTransactionsTitle, 'Exchange history destination'),
    ]) {
      final row = find.text(label);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text(destination), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(ExchangeSettingsView), findsOneWidget);
    }
    router.pop();
    current = const ExchangeAccessSignedOut(ExchangeEnvironment.mainnet);
    router.pushNamed<void>(ExchangeAccessSettingsNavigation.name);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BullSwitch));
    await tester.pumpAndSettle();
    verify(lifecycle.disableAccess).called(1);
    expect(find.byType(ExchangeSettingsView), findsOneWidget);
    expect(tester.widget<BullSwitch>(find.byType(BullSwitch)).value, isFalse);
    expect(find.text(loc.exchangeAccessSignIn.toUpperCase()), findsNothing);

    current = const ExchangeAccessSignedIn(_testSession);
    changes.add(current);
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.exchangeSettingsRecipientsTitle));
    await tester.pumpAndSettle();
    expect(find.text('Pay destination'), findsOneWidget);
    current = const ExchangeAccessSignedOut(ExchangeEnvironment.mainnet);
    changes.add(current);
    await tester.pumpAndSettle();
    expect(find.text('Pay destination'), findsNothing);
    expect(find.text(loc.exchangeAccessSignIn.toUpperCase()), findsOneWidget);
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/settings/exchange-access',
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
