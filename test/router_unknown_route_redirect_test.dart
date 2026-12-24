import 'package:bb_mobile/localizations.dart';
import 'package:bb_mobile/router.dart';
import 'package:bull_exchange/bull_exchange.dart'
    show BullExchangeNavigation, ExchangeGuardedPaths, ExchangeRouteGuard;
import 'package:bull_ui/app_theme.dart';
import 'package:exchange/exchange.dart' show ExchangeAvailability;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview/routes.dart';
import 'package:primitives/primitives.dart' show Ok;
import 'package:settings/settings.dart' show SettingsNavigation;
import 'package:startup/setup.dart' show StartupLocalizations;
import 'package:startup/startup.dart' show RouteErrorView;

void main() {
  ({GoRouter router, int Function() errorBuilds, int Function() guardChecks})
  buildTestRouter({
    required String initialLocation,
    String? Function(BuildContext, String)? silentRedirect,
  }) {
    final navKey = GlobalKey<NavigatorState>();
    var errorBuildCount = 0;
    var guardCheckCount = 0;

    final exchangeGuard = ExchangeRouteGuard(
      navigatorKey: navKey,
      checkAvailability: () async {
        guardCheckCount++;
        return const Ok(ExchangeAvailability.signInRequired);
      },
      resolveAccess: () async => const Ok(null),
      paths:
          ExchangeGuardedPaths.mounted +
          ExchangeGuardedPaths.settingsUnder(SettingsNavigation.homePath),
    );

    final router = GoRouter(
      navigatorKey: navKey,
      initialLocation: initialLocation,
      onEnter: (context, current, next, router) => AppRouter.guardOnEnter(
        context,
        current,
        next,
        router,
        exchangeGuard: exchangeGuard,
      ),
      redirect: (context, state) => AppRouter.resolveRedirect(
        context,
        state,
        isArkDisabled: false,
        silentRedirect: silentRedirect ?? (_, _) => null,
      ),
      routes: [
        ShellRoute(
          builder: (context, state, child) => PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              context.goNamed(WalletRoute.walletHome.name);
            },
            child: Scaffold(body: child),
          ),
          routes: [
            GoRoute(
              path: WalletRoute.walletHome.path,
              name: WalletRoute.walletHome.name,
              builder: (_, _) => const Text('WALLET_OVERVIEW'),
            ),
          ],
        ),
        GoRoute(path: '/buy', builder: (_, _) => const Text('BUY_SCREEN')),
        GoRoute(
          path: BullExchangeNavigation.authPath,
          builder: (_, _) => const Text('EXCHANGE_AUTH'),
        ),
        GoRoute(path: '/valid', builder: (_, _) => const Text('VALID_SCREEN')),
        GoRoute(
          path: '/silent-trigger',
          builder: (_, _) => const Text('SILENT_TRIGGER_SCREEN'),
        ),
      ],
      errorBuilder: (context, state) {
        errorBuildCount++;
        return const RouteErrorView();
      },
    );

    return (
      router: router,
      errorBuilds: () => errorBuildCount,
      guardChecks: () => guardCheckCount,
    );
  }

  Future<void> pumpRouterApp(WidgetTester tester, GoRouter router) async {
    await tester.pumpWidget(
      MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          StartupLocalizations.delegate,
          ...appLocalizationsDelegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'cold unknown route /missing redirects to /wallet with zero error frames',
    (tester) async {
      final harness = buildTestRouter(initialLocation: '/missing');
      addTearDown(harness.router.dispose);

      await pumpRouterApp(tester, harness.router);

      expect(harness.errorBuilds(), 0);
      expect(find.byType(RouteErrorView), findsNothing);
      expect(find.text('WALLET_OVERVIEW'), findsOneWidget);
      expect(harness.router.state.uri.path, WalletRoute.walletHome.path);
      expect(harness.guardChecks(), 0);
    },
  );

  testWidgets(
    'warm unknown route from /wallet to /missing redirects to /wallet and back is safe',
    (tester) async {
      final harness = buildTestRouter(
        initialLocation: WalletRoute.walletHome.path,
      );
      addTearDown(harness.router.dispose);

      await pumpRouterApp(tester, harness.router);
      expect(find.text('WALLET_OVERVIEW'), findsOneWidget);

      harness.router.go('/missing');
      await tester.pumpAndSettle();

      expect(harness.errorBuilds(), 0);
      expect(find.byType(RouteErrorView), findsNothing);
      expect(find.text('WALLET_OVERVIEW'), findsOneWidget);
      expect(harness.router.state.uri.path, WalletRoute.walletHome.path);

      expect(harness.router.canPop(), isFalse);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();

      expect(harness.errorBuilds(), 0);
      expect(find.text('WALLET_OVERVIEW'), findsOneWidget);
      expect(harness.router.state.uri.path, WalletRoute.walletHome.path);
    },
  );

  testWidgets(
    'cold and warm /buy/missing bypass exchange guard and redirect to /wallet',
    (tester) async {
      final cold = buildTestRouter(initialLocation: '/buy/missing');
      addTearDown(cold.router.dispose);

      await pumpRouterApp(tester, cold.router);

      expect(cold.errorBuilds(), 0);
      expect(cold.guardChecks(), 0);
      expect(find.byType(RouteErrorView), findsNothing);
      expect(find.text('WALLET_OVERVIEW'), findsOneWidget);
      expect(cold.router.state.uri.path, WalletRoute.walletHome.path);

      cold.router.go('/buy/missing');
      await tester.pumpAndSettle();

      expect(cold.errorBuilds(), 0);
      expect(cold.guardChecks(), 0);
      expect(find.text('WALLET_OVERVIEW'), findsOneWidget);
      expect(cold.router.state.uri.path, WalletRoute.walletHome.path);
    },
  );

  testWidgets('valid /buy route remains protected by ExchangeRouteGuard', (
    tester,
  ) async {
    final harness = buildTestRouter(
      initialLocation: WalletRoute.walletHome.path,
    );
    addTearDown(harness.router.dispose);

    await pumpRouterApp(tester, harness.router);

    harness.router.go('/buy');
    await tester.pumpAndSettle();

    expect(harness.guardChecks(), 1);
    expect(find.text('BUY_SCREEN'), findsNothing);
    expect(find.text('EXCHANGE_AUTH'), findsOneWidget);
    expect(harness.errorBuilds(), 0);
  });

  testWidgets('valid routes and silent redirect remain unchanged', (
    tester,
  ) async {
    final harness = buildTestRouter(
      initialLocation: '/valid',
      silentRedirect: (_, path) =>
          path == '/silent-trigger' ? WalletRoute.walletHome.path : null,
    );
    addTearDown(harness.router.dispose);

    await pumpRouterApp(tester, harness.router);

    expect(find.text('VALID_SCREEN'), findsOneWidget);
    harness.router.go('/silent-trigger');
    await tester.pumpAndSettle();

    expect(find.text('SILENT_TRIGGER_SCREEN'), findsNothing);
    expect(find.text('WALLET_OVERVIEW'), findsOneWidget);
    expect(harness.router.state.uri.path, WalletRoute.walletHome.path);
    expect(harness.errorBuilds(), 0);
  });

  testWidgets('non-unknown-route exception still renders RouteErrorView', (
    tester,
  ) async {
    final harness = buildTestRouter(
      initialLocation: '/valid',
      silentRedirect: (_, path) {
        if (path == '/valid') {
          throw StateError('unexpected redirect failure');
        }
        return null;
      },
    );
    addTearDown(harness.router.dispose);

    await pumpRouterApp(tester, harness.router);

    expect(harness.errorBuilds(), greaterThanOrEqualTo(1));
    expect(find.byType(RouteErrorView), findsOneWidget);
  });
}
