import 'package:exchange/setup.dart';
import 'package:exchange/testing.dart';

import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullFadingLinearProgress, bullUiLocalizationsDelegate;
import 'package:exchange_pages/exchange_pages.dart' show ExchangeDisableSheet;
import 'package:exchange/exchange.dart';
import 'package:bull_exchange/bull_exchange.dart';
import 'package:bull_exchange/testing.dart';
import 'package:bb_mobile/generated/novlang/novlang_bull_exchange_localizations.dart';
import 'package:bb_mobile/generated/l10n/localization.dart';
import 'package:preferences/preferences.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show NetworkEnv, Ok;
import 'package:novlang/novlang.dart';

const _testSession = ExchangeSession(
  environment: ExchangeEnvironment.mainnet,
  epoch: 1,
  sessionId: 'test',
);

class _Access extends Mock implements ExchangeAccessLifecycle {}

class _LimitOrders extends Mock implements ExchangeLimitOrders {}

class _Preferences extends Mock implements Preferences {}

class _ExchangeBloc extends MockBloc<ExchangeEvent, ExchangeState>
    implements ExchangeBloc {}

class _UnreadBloc extends MockBloc<SupportUnreadEvent, SupportUnreadState>
    implements SupportUnreadBloc {}

/// The blocs ExchangeSessionScope provides above the exchange routes.
Widget _scoped(_ExchangeBloc exchange, Widget child) {
  final unread = _UnreadBloc();
  when(() => unread.state).thenReturn(const UnreadSignedOut());
  return MultiBlocProvider(
    providers: [
      BlocProvider<ExchangeBloc>.value(value: exchange),
      BlocProvider<SupportUnreadBloc>.value(value: unread),
    ],
    child: child,
  );
}

BullExchangeFeature _mount({
  required Exchange Function() exchange,
  void Function(BuildContext)? onExit,
  ExchangeSettingsHost? settings,
}) => BullExchangeFeature.mount(
  exchange: exchange,
  preferences: () => throw StateError('Unexpected preferences'),
  isSuperuser: (_) => false,
  homePath: '/home',
  onExit: onExit ?? (_) {},
  shortcuts: (_) => const SizedBox.shrink(),
  announcements: (_) => const SizedBox.shrink(),
  settings: settings,
);

List<RouteBase> _routes(BullExchangeFeature feature) => [
  ?feature.dashboardRoute,
  ...feature.routes,
];

final _loading = find.byWidgetPredicate(
  (widget) => widget is BullFadingLinearProgress && widget.trigger,
);

void main() {
  test('landing copy retains the App Store vocabulary override', () async {
    final apple = await const NovlangExchangeLocalizationsDelegate(
      NovlangPolicy.apple,
    ).load(const Locale('en'));
    final unrestricted = await const NovlangExchangeLocalizationsDelegate(
      NovlangPolicy.none,
    ).load(const Locale('en'));

    expect(apple.exchangeWebsiteOnlyButton, 'Go to the Bull Bitcoin website');
    expect(
      unrestricted.exchangeWebsiteOnlyButton,
      'Go to the exchange website',
    );
    expect(apple.exchangeWebsiteOnlyHeadline, 'Bull\nBitcoin');
    expect(
      apple.exchangeLandingDisclaimerLegal,
      unrestricted.exchangeLandingDisclaimerLegal,
    );
  });

  testWidgets('support login preserves the authentication source and draft', (
    tester,
  ) async {
    final lifecycle = _Access();
    when(() => lifecycle.current)
        .thenReturn(const ExchangeAccessSignedOut(ExchangeEnvironment.mainnet));
    when(() => lifecycle.enable(forSupport: true))
        .thenAnswer((_) async => const Ok(null));
    final capability = exchangeForTesting(access: lifecycle);
    final feature = _mount(exchange: () => capability);
    GoRouterState? authentication;
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const Scaffold()),
        ?feature.supportChatRoute,
        GoRoute(
          path: '/auth',
          name: BullExchangeNavigation.authName,
          builder: (_, state) {
            authentication = state;
            return const Scaffold(body: Text('Authentication'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: AppTheme.themeData(AppThemeType.light),
        locale: const Locale('en'),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ExchangeLocalizations.delegate,
          ...AppLocalizations.localizationsDelegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
    await tester.pumpAndSettle();
    const draft = ExchangeSupportChatDraft(initialMessage: 'Help');
    router.pushNamed(ExchangeSupportChatNavigation.routeName, extra: draft);
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Scaffold).last);
    await tester.tap(
      find.text(AppLocalizations.of(context).exchangeLoginButton.toUpperCase()),
    );
    await tester.pumpAndSettle();

    verify(() => lifecycle.enable(forSupport: true)).called(1);
    expect(authentication?.extra, same(draft));
    expect(authentication?.uri.queryParameters['from'], 'support');
  });

  testWidgets(
    'injected network refusal redirects before exchange presentation',
    (tester) async {
      final preferences = _Preferences();
      when(preferences.readActiveEnvironment)
          .thenAnswer((_) async => const Ok(Environment.regtest));
      final capability = exchangeForTesting(
        sessionPreferences: preferences,
        basicAuth: ExchangeCredentials.openBasicAuth(
          InMemoryExchangeCredentialStorage(),
        ),
      );
      final router = GoRouter(
        initialLocation: BullExchangeNavigation.landingPath,
        routes: [
          GoRoute(path: '/home', builder: (_, _) => const Text('home')),
          ..._routes(_mount(exchange: () => capability)),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      verify(preferences.readActiveEnvironment).called(1);
    },
  );

  for (final (entry, expires) in [
    ('push', false),
    ('go', false),
    ('push', true),
    ('hub', false),
  ]) {
    testWidgets(
      'settings from $entry stays after ${expires ? 'expiry' : 'logout and disable'}',
      (tester) async {
        final access = _Access();
        final changes = StreamController<ExchangeAccess>.broadcast();
        ExchangeAccess current = const ExchangeAccessSignedIn(_testSession);
        when(() => access.current).thenAnswer((_) => current);
        when(access.watch).thenAnswer((_) => changes.stream);
        final cleanup = Completer<void>();
        when(access.signOut).thenAnswer((_) async {
          current = const ExchangeAccessSignOutIncomplete(
            ExchangeCleanupTarget.signedOut,
          );
          changes.add(current);
          await cleanup.future;
          current = const ExchangeAccessSignedOut(ExchangeEnvironment.mainnet);
          changes.add(current);
          return const Ok(null);
        });
        when(access.disableAccess).thenAnswer((_) async {
          current = const ExchangeAccessDisabled();
          changes.add(current);
          return const Ok(null);
        });
        const summary = UserSummary(
          userNumber: 42,
          groups: [],
          profile: UserProfile(firstName: 'Test', lastName: 'Account'),
          email: '',
          balances: [],
          dca: UserDca(isActive: false),
          autoBuy: UserAutoBuy(
            isActive: false,
            addresses: UserAutoBuyAddresses(),
          ),
        );
        final limitOrders = _LimitOrders();
        when(limitOrders.listActive).thenAnswer((_) async => const Ok([]));
        when(limitOrders.listActiveCached)
            .thenAnswer((_) async => const Ok([]));
        when(limitOrders.listActiveAuthorized).thenAnswer(
          (_) async => const Ok(
            LimitOrderActiveSnapshot(
              orders: [],
              effectiveOpenCount: 0,
              hasUnresolvedContradiction: false,
            ),
          ),
        );
        when(limitOrders.listRecent).thenAnswer((_) async => const Ok([]));
        final capability = exchangeForTesting(
          access: access,
          getUserSummary: (_) async => const Ok(summary),
          limitOrders: limitOrders,
        );
        final feature = _mount(
          exchange: () => capability,
          onExit: (_) => fail('Dashboard must not replace settings'),
          settings: ExchangeSettingsHost(
            networkOf: (_) => NetworkEnv.mainnet,
            isSuperuser: (_) => false,
            onOpenRecipients: (_) async {},
            onOpenTransactions: (_) async {},
          ),
        );
        final cubit = _ExchangeBloc();
        when(() => cubit.state).thenReturn(
          const ExchangeLoaded(
            session: _testSession,
            summary: summary,
            announcements: AnnouncementsShown([]),
            refresh: RefreshIdle(),
            dcaStop: DcaStopIdle(),
          ),
        );
        final router = GoRouter(
          initialLocation: entry == 'hub' ? '/settings' : '/home',
          routes: [
            ShellRoute(
              builder: (_, _, child) => child,
              routes: [
                GoRoute(
                  path: '/home',
                  builder: (context, _) => TextButton(
                    onPressed: () {
                      if (entry == 'push') {
                        context.pushNamed<void>(
                          BullExchangeNavigation.dashboardName,
                        );
                      } else {
                        context.goNamed(BullExchangeNavigation.dashboardName);
                      }
                    },
                    child: const Text('Wallet Home'),
                  ),
                ),
                ..._routes(feature),
              ],
            ),
            GoRoute(
              path: '/settings',
              builder: (context, _) => Scaffold(
                body: TextButton(
                  onPressed: () =>
                      ExchangeAccessSettingsNavigation.open(context),
                  child: const Text('Settings hub'),
                ),
              ),
              routes: feature.settingsRoutes,
            ),
          ],
        );
        addTearDown(router.dispose);
        addTearDown(cubit.close);
        addTearDown(changes.close);
        await tester.pumpWidget(
          _scoped(
            cubit,
            MaterialApp.router(
              theme: AppTheme.themeData(AppThemeType.light),
              locale: const Locale('en'),
              localizationsDelegates: const [
                bullUiLocalizationsDelegate,
                ExchangeLocalizations.delegate,
                ...AppLocalizations.localizationsDelegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (entry == 'hub') {
          await tester.tap(find.text('Settings hub'));
        } else {
          await tester.tap(find.text('Wallet Home'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Exchange account'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          expect(find.byType(ExchangeHomeView), findsOne);
          await tester.tap(find.byTooltip('Exchange account'));
        }
        await tester.pumpAndSettle();
        if (expires) {
          current = const ExchangeAccessExpiring(_testSession);
          changes.add(current);
        } else {
          await tester.tap(find.bySemanticsLabel('Log out'));
          await tester.pumpAndSettle();
          await tester.tap(
            find.descendant(
              of: find.byType(ExchangeDisableSheet),
              matching: find.bySemanticsLabel('Log out'),
            ),
          );
        }
        await tester.pumpAndSettle();
        expect(find.byType(ExchangeSettingsView), findsOne);
        expect(
          find.byType(ExchangeHomeView, skipOffstage: false),
          findsNothing,
        );
        if (expires) {
          current = const ExchangeAccessSignedOut(ExchangeEnvironment.mainnet);
          changes.add(current);
        } else {
          cleanup.complete();
        }
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Sign in or create an account'), findsOne);
        if (!expires) {
          await tester.tap(find.byType(Switch));
          await tester.pumpAndSettle();
          expect(find.byType(ExchangeSettingsView), findsOne);
          expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
        }
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(
          find.text(entry == 'push' ? 'Wallet Home' : 'Settings hub'),
          findsOne,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  Future<
    ({
      StreamController<ExchangeAccess> changes,
      void Function(ExchangeAccess) set,
    })
  >
  pumpTrade(WidgetTester tester, {void Function(BuildContext)? onExit}) async {
    final exchange = _Access();
    final changes = StreamController<ExchangeAccess>.broadcast();
    ExchangeAccess current = const ExchangeAccessSignedIn(_testSession);
    when(() => exchange.current).thenAnswer((_) => current);
    when(exchange.watch).thenAnswer((_) => changes.stream);
    final capability = exchangeForTesting(access: exchange);
    final cubit = _ExchangeBloc();
    when(() => cubit.state).thenReturn(const ExchangeSignedOut());
    final router = GoRouter(
      initialLocation: BullExchangeNavigation.dashboardPath,
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const Text('home')),
        ..._routes(_mount(exchange: () => capability, onExit: onExit)),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(cubit.close);
    addTearDown(changes.close);
    await tester.pumpWidget(
      _scoped(
        cubit,
        MaterialApp.router(
          theme: AppTheme.themeData(AppThemeType.light),
          locale: const Locale('en'),
          localizationsDelegates: const [
            bullUiLocalizationsDelegate,
            ExchangeLocalizations.delegate,
            ...AppLocalizations.localizationsDelegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return (
      changes: changes,
      set: (ExchangeAccess access) {
        current = access;
        changes.add(access);
      },
    );
  }

  testWidgets(
    'an open Trade screen returns home when sign-out turns exchange off',
    (tester) async {
      var exits = 0;
      final trade = await pumpTrade(
        tester,
        onExit: (context) {
          exits++;
          context.go('/home');
        },
      );
      expect(_loading, findsOneWidget);

      // Explicit sign-out reports an incomplete cleanup, then disabled access.
      trade.set(const ExchangeAccessSignOutIncomplete());
      await tester.pump();
      await tester.pump();
      trade.set(const ExchangeAccessDisabled());
      await tester.pump();
      await tester.pump();

      expect(find.byType(ExchangeLandingView), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(exits, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('an open Trade screen leaves for sign-in when the session ends', (
    tester,
  ) async {
    const signedIn = ExchangeAccessSignedIn(_testSession);
    const signedOut = ExchangeAccessSignedOut(ExchangeEnvironment.mainnet);
    final exchange = _Access();
    final changes = StreamController<ExchangeAccess>.broadcast();
    ExchangeAccess current = signedIn;
    when(() => exchange.current).thenAnswer((_) => current);
    when(exchange.watch).thenAnswer((_) => changes.stream);
    final capability = exchangeForTesting(access: exchange);
    final cubit = _ExchangeBloc();
    // The bloc is signed out once the session ends.
    when(() => cubit.state).thenReturn(const ExchangeSignedOut());
    final router = GoRouter(
      initialLocation: BullExchangeNavigation.dashboardPath,
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const Text('home')),
        ..._routes(_mount(exchange: () => capability)),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      _scoped(
        cubit,
        MaterialApp.router(
          theme: AppTheme.themeData(AppThemeType.light),
          locale: const Locale('en'),
          localizationsDelegates: const [
            bullUiLocalizationsDelegate,
            ExchangeLocalizations.delegate,
            ...AppLocalizations.localizationsDelegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(_loading, findsOneWidget);
    expect(find.byType(ExchangeLandingView), findsNothing);

    current = signedOut;
    changes.add(signedOut);
    await tester.pump();
    await tester.pump();

    expect(find.byType(ExchangeLandingView), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await changes.close();
    await cubit.close();
  });
}
