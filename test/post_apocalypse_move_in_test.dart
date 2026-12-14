import 'dart:async';
import 'dart:io';

import 'package:apocalypse/apocalypse.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bb_mobile/locator.dart';
import 'package:bb_mobile/overview_router.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:bull_quick_actions/bull_quick_actions.dart';
import 'package:bull_quick_actions/setup.dart';
import 'package:bull_tor/tor_adapter.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegate;
import 'package:bull_ui/pages.dart' show WalletDetailBalanceCard;
import 'package:drift/native.dart';
import 'package:electrum/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:labels/testing.dart';
import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:material_ui/material_ui.dart';
import 'package:mempool/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:overview/overview.dart';
import 'package:overview/routes.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/setup.dart' show PostApocalypseFeature;
import 'package:preferences/preferences.dart' hide Language;
import 'package:preferences/testing.dart';
import 'package:primitives/primitives.dart';
import 'package:receive/receive.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart';
import 'package:secrets/testing.dart';
import 'package:send/send.dart' show Consolidation;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:swap_feature/testing.dart';
import 'package:sync/sync.dart' show WalletKey;

import '../packages/electrum/test/electrum_test_database.dart';
import 'features/overview/support/overview_home_harness.dart';
import 'support/inventory_fixture.dart';
import 'support/owner_databases.dart';
import 'support/preferences_database.dart';

class _Consolidation extends Mock implements Consolidation {}

class _MockTransferBloc extends Mock implements TransferBloc {}

class _FakeReceive extends Fake implements Receive {}

class _QaStorage extends Fake implements QuickActionsStorage {
  @override
  Future<String?> read(String key) async => null;
}

class _Env extends Fake implements ActiveEnvironmentReader {
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => const Ok(Environment.regtest);
}

class _Paths extends PathProviderPlatform {
  final String path;

  _Paths(this.path);

  @override
  Future<String> getApplicationDocumentsPath() async => path;
  @override
  Future<String> getTemporaryPath() async => path;
  @override
  Future<String> getApplicationSupportPath() async => path;
}

class _NativeTor implements TorNativeInitializer {
  @override
  Future<void> initialize() async {}
}

class _FakePa extends Fake implements PostApocalypse {
  @override
  final ValueNotifier<bool> activated = ValueNotifier<bool>(false);
  @override
  final ValueNotifier<int?> balanceSat = ValueNotifier<int?>(null);
  @override
  void rememberBalance(int? value) =>
      balanceSat.value = activated.value ? value : null;
  @override
  Future<Result<Never, PostApocalypseFailure>> syncedWallet() async =>
      const Err(PostApocalypseNoDefaultWallet());
  void dispose() {
    activated.dispose();
    balanceSat.dispose();
  }
}

void main() {
  setUpAll(() => registerFallbackValue(const TransferStarted()));

  testWidgets('Home Receive routing', (tester) async {
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = prev);
    final home = OverviewHomeHarness();
    home.source.publish(snapshot(.ready, [homeWallet('btc', isDefault: true)]));
    home.amountPreferences.publish((
      bitcoinUnit: .sats,
      currencyCode: 'CAD',
      hideAmounts: false,
    ));
    final qa = QuickActionsFeature.mount(
      storage: _QaStorage(),
      warning: (_) {},
      isIOS: false,
      exchangeVisible: () => Stream.value(false),
      exchangeEntry: () => const Stream.empty(),
      exchangeOffered: () => const Stream.empty(),
    );
    final pa = _FakePa();
    final dr = PostApocalypseDefaultReceive(activeEnvironment: _Env());
    addTearDown(() {
      qa.close();
      pa.dispose();
      dr.dispose();
    });
    locator.pushNewScope();
    addTearDown(() async => locator.popScope());
    locator
      ..registerSingleton<OverviewHomeController>(home.controller)
      ..registerSingleton<PostApocalypse>(pa)
      ..registerSingleton<PostApocalypseDefaultReceive>(dr);

    final router = GoRouter(
      initialLocation: WalletRoute.walletHome.path,
      routes: [
        ShellRoute(
          builder: (_, _, child) => Scaffold(body: child),
          routes: [
            OverviewRouter.walletHomeRoute(
              arkHost: null,
              quickActions: () => qa.quickActions,
              exchangePrompt: () => qa.exchangePrompt,
              onQuickAction: (_, _) {},
              onCustomizeQuickActions: (_) {},
              onActivateExchange: (_) {},
              watchUnreadSupportMessages: (_) => 0,
              announcements: () => const SizedBox.shrink(),
              networkWalletProvisioning: () => throw StateError('unused'),
            ),
          ],
        ),
        GoRoute(
          name: 'receiveBitcoin',
          path: '/receive/bitcoin',
          builder: (_, s) => Text('Normal:${s.extra == null}'),
        ),
        GoRoute(
          name: PostApocalypseNavigation.receiveName,
          path: PostApocalypseNavigation.receivePath,
          builder: (_, _) => const Text('PA Receive'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          RepositoryProvider<Consolidation>.value(value: _Consolidation()),
          BitcoinPriceFixture.prices(loadingPrice: true),
          BitcoinPriceFixture.chart(),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.themeData(AppThemeType.light),
          locale: const Locale('en'),
          localizationsDelegates: [
            ...appLocalizationsDelegates,
            bullUiLocalizationsDelegate,
            QuickActionsLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    Future<void> pumpNav() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
    }

    Future<void> check(Future<void> Function() act, String expected) async {
      await act();
      await pumpNav();
      expect(find.text(expected), findsOneWidget);
      router.pop();
      await pumpNav();
    }

    Future<void> checkTap(String expected) =>
        check(() => tester.tap(find.text('Receive')), expected);

    await checkTap('Normal:true');
    await dr.setEnabled(true);
    await checkTap('Normal:true');
    await dr.setEnabled(false);
    pa.activated.value = true;
    await checkTap('Normal:true');
    await dr.setEnabled(true);
    await checkTap('PA Receive');
    final ctx = tester.element(find.text('Receive'));
    await check(
      () async => openOverviewReceiveForTest(ctx, (
        key: WalletKey(id: 'btc', network: BitcoinNetwork.regtest),
        scriptType: ScriptType.bip84,
        signsLocally: true,
      )),
      'Normal:false',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(home.close);
  });

  group('Post-Apocalypse wallet Apocalypse button', () {
    Future<
      ({String btcId, OverviewHomeHarness home, List<TransferEvent> events})
    >
    mountWalletPage(WidgetTester tester, {int? balanceSat = 0}) async {
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('pa_move_in_'),
      );
      if (dir == null) throw StateError('temp dir unavailable');
      final prevPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(dir.path);
      FakeSecureStoragePlatform().install();
      SharedPreferences.setMockInitialValues({});
      final prevPrefs = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final db = SqliteDatabase(NativeDatabase.memory());
      final edb = ElectrumTestDatabase(NativeDatabase.memory());
      PreferencesDatabase? prefsDb;
      await locator.pushNewScopeAsync();
      registerTestOwnerDatabases(locator);
      final inv = await tester.runAsync(
        () => InventoryFixture.compose(dir, locator),
      );
      if (inv == null) throw StateError('inventory unavailable');
      locator.registerSingleton<TorNativeInitializer>(_NativeTor());
      final home = OverviewHomeHarness();
      GoRouter? router;

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        router?.dispose();
        await tester.runAsync(() async {
          await locator.popScope();
          await home.close();
          await inv.close();
          await prefsDb?.close();
          await edb.close();
          await db.close();
          PathProviderPlatform.instance = prevPaths;
          SharedPreferencesAsyncPlatform.instance = prevPrefs;
          await dir.delete(recursive: true);
        });
      });

      final setup = await tester.runAsync(
        () => AppLocator.setup(
          locator,
          openLabels: (l, f, o) async => Ok(
            createLabelsForTesting(
              database: db,
              listAttributedFreezes: l,
              freezeAttributedOutpoints: f,
              openWallet: o,
            ),
          ),
          openElectrum: (r, t) async => Ok(
            createElectrumForTesting(database: edb, readPreferences: r, tor: t),
          ),
          openPreferences: () async {
            final owner = await createPreferencesDatabase(copySettingsFrom: db);
            prefsDb = owner;
            return Ok(PreferencesTesting.fromDao(PreferencesDao(owner)));
          },
          openMempool: (t, h) async =>
              Ok(createMempoolForTesting(database: db, tor: t, torHttp: h)),
          startPayjoinRecovery: false,
          startOrderSwapWatcher: false,
          startAutoswapWatcher: false,
        ),
      );
      expect(setup, isA<Ok<void, Failure>>());

      late String btcId;
      await tester.runAsync(() async {
        final prefs = locator<Preferences>();
        expect(await prefs.setIsSuperuser(true), isA<Ok>());
        expect(await prefs.setIsDevMode(true), isA<Ok>());
        expect(await prefs.setEnvironment(Environment.regtest), isA<Ok>());
        await locator<PostApocalypseFeature>().refresh();
        final fp = (await locator<Secrets>().import(
          words: '${'abandon ' * 11}about'.split(' '),
          language: Language.english,
        ) as Ok<Secret, SecretFailure>).value.id.hex;
        btcId = 'wpkh([$fp/84h/1h/0h]):regtest';
        expect(
          await inv.inventory.registerWallet(
            RegisteredWallet(
              id: btcId,
              secretFingerprint: fp,
              masterFingerprint: fp,
              signer: 'local',
              network: 'bitcoinRegtest',
              xpub: 'tpub',
              externalDescriptor: 'wpkh([$fp/84h/1h/0h]tpub/0/*)',
              internalDescriptor: 'wpkh([$fp/84h/1h/0h]tpub/1/*)',
              label: null,
              birthday: null,
              isDefault: true,
            ),
          ),
          isA<Ok>(),
        );
        expect(await locator<PostApocalypse>().activate(), isA<Ok>());
        await locator.unregister<OverviewHomeController>();
        locator.registerSingleton<OverviewHomeController>(home.controller);
      });

      home.source.publish(
        snapshot(OverviewCatalogueStatus.ready, [
          homeWallet(btcId, isDefault: true, balanceSat: balanceSat),
        ]),
      );
      await tester.runAsync(flushEvents);

      final events = <TransferEvent>[];
      final bloc = _MockTransferBloc();
      final loadArk = LoadInternalArkTransferUsecase(() => null);
      final ark = InternalArkTransferCubit(
        loadArk,
        ReviewInternalArkTransferUsecase(loadArk, _FakeReceive()),
      );
      when(() => bloc.state).thenReturn(const TransferState(isStarting: false));
      when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
      when(() => bloc.add(any())).thenAnswer(
        (i) => events.add(i.positionalArguments.first as TransferEvent),
      );
      when(() => bloc.close()).thenAnswer((_) async {});

      router = GoRouter(
        initialLocation: PostApocalypseNavigation.walletPath,
        routes: [
          ...locator<PostApocalypseFeature>().routes,
          SwapRouter.route(createTransfer: () => bloc, createArk: () => ark),
        ],
      );

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BitcoinPriceFixture.prices(
              amountDisplay: (
                bitcoinUnit: BitcoinUnit.sats,
                currencyCode: 'CAD',
                hideAmounts: false,
              ),
              bitcoinPrice: 100000.0,
            ),
            BitcoinPriceFixture.chart(),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            theme: AppTheme.themeData(AppThemeType.light),
            locale: const Locale('en'),
            localizationsDelegates: [
              ...appLocalizationsDelegates,
              bullUiLocalizationsDelegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      final clock = Stopwatch()..start();
      while (find.byType(WalletDetailBalanceCard).evaluate().isEmpty &&
          clock.elapsed < const Duration(seconds: 5)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.text('Post-Apocalypse'), findsOneWidget);
      expect(find.byType(WalletDetailBalanceCard), findsOneWidget);
      return (btcId: btcId, home: home, events: events);
    }

    testWidgets(
      'shows Apocalypse button with coins and tapping opens MAX transfer',
      (tester) async {
        final ctx = await mountWalletPage(tester, balanceSat: 12000);
        expect(find.text('Apocalypse'), findsOneWidget);

        await tester.tap(find.text('Apocalypse'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(
          ctx.events,
          contains(
            TransferStarted(
              fromWalletId: ctx.btcId,
              toWalletId: 'post_apocalypse',
              max: true,
              review: true,
            ),
          ),
        );
      },
    );

    testWidgets('hides Apocalypse button when Secure Bitcoin has zero coins', (
      tester,
    ) async {
      await mountWalletPage(tester, balanceSat: 0);
      expect(find.text('Apocalypse'), findsNothing);
    });

    testWidgets(
      'hides Apocalypse button while Secure Bitcoin balance is null',
      (tester) async {
        await mountWalletPage(tester, balanceSat: null);
        expect(find.text('Apocalypse'), findsNothing);
      },
    );

    testWidgets(
      'hides Apocalypse button immediately when Secure Bitcoin balance drops to zero',
      (tester) async {
        final ctx = await mountWalletPage(tester, balanceSat: 12000);
        expect(find.text('Apocalypse'), findsOneWidget);

        ctx.home.source.publish(
          snapshot(OverviewCatalogueStatus.ready, [
            homeWallet(ctx.btcId, isDefault: true, balanceSat: 0),
          ]),
        );
        await tester.runAsync(flushEvents);
        await tester.pump();
        expect(find.text('Apocalypse'), findsNothing);
      },
    );

    testWidgets(
      'shows Apocalypse button with mode on and coins, hides it with mode on and zero coins',
      (tester) async {
        final ctx = await mountWalletPage(tester, balanceSat: 12000);
        await tester.runAsync(() => locator<Apocalypse>().turnOn());
        await tester.pump();
        expect(find.byType(EccSpendsDisabledNote), findsOneWidget);
        expect(find.text('Apocalypse'), findsOneWidget);

        ctx.home.source.publish(
          snapshot(OverviewCatalogueStatus.ready, [
            homeWallet(ctx.btcId, isDefault: true, balanceSat: 0),
          ]),
        );
        await tester.runAsync(flushEvents);
        await tester.pump();
        expect(find.byType(EccSpendsDisabledNote), findsOneWidget);
        expect(find.text('Apocalypse'), findsNothing);
      },
    );
  });
}
