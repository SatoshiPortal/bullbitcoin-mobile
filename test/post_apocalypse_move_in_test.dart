import 'dart:async';
import 'dart:io';

import 'package:address_view/address_view.dart';
import 'package:apocalypse/apocalypse.dart';
import 'package:bb_mobile/apocalypse_gate.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bb_mobile/locator.dart';
import 'package:bb_mobile/overview_router.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_pricer/bull_pricer.dart';
import 'package:bull_pricer/testing.dart';
import 'package:bull_quick_actions/bull_quick_actions.dart';
import 'package:bull_quick_actions/setup.dart';
import 'package:bull_tor/tor_adapter.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullSegmented, bullUiLocalizationsDelegate;
import 'package:bull_ui/pages.dart' show WalletDetailBalanceCard;
import 'package:drift/native.dart';
import 'package:electrum/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:labels/labels.dart';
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
import 'package:receive/setup.dart' show ReceiveFeature, ReceiveLocalizations;
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart';
import 'package:secrets/testing.dart';
import 'package:send/send.dart' show Consolidation;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:swap_feature/testing.dart';
import 'package:swaps/swaps.dart' as swaps;
import 'package:sync/sync.dart' show SyncNotFoundFailure, WalletKey;
import 'package:transactions/transactions.dart';

import '../packages/electrum/test/electrum_test_database.dart';
import 'features/overview/support/overview_home_harness.dart';
import 'support/inventory_fixture.dart';
import 'support/owner_databases.dart';
import 'support/preferences_database.dart';

class _Consolidation extends Mock implements Consolidation {}

class _MockTransferBloc extends Mock implements TransferBloc {}

class _FakeReceive extends Fake implements Receive {}

class _PayjoinReceiver extends Mock implements PayjoinReceiver {}

class _PayjoinSender extends Mock implements PayjoinSender {}

class _PayjoinSessions extends Mock implements PayjoinSessions {}

class _PayjoinPolicyAccess extends Mock implements PayjoinPolicyAccess {}

class _SwapRouting extends Mock implements swaps.SwapRouting {}

class _BoltzSwaps extends Mock implements swaps.BoltzSwaps {}

class _SwapWatcher extends Mock implements swaps.SwapWatcher {}

class _WatchSwapUsecase extends Mock implements swaps.WatchSwapUsecase {}

class _GetSwapLimitsAndFees extends Mock
    implements swaps.GetSwapLimitsAndFeesUsecase {}

class _Transactions extends Mock implements Transactions {}

class _AddressView extends Mock implements AddressView {}

class _Labels extends Mock implements Labels {}

class _Preferences extends Mock implements Preferences {}

class _Inventory extends Mock implements WalletInventory {}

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

class _FakeApoc extends Fake implements Apocalypse {
  @override
  final ValueNotifier<ApocalypseState> state = ValueNotifier(
    const ApocalypseState.initial(),
  );
  @override
  final ValueNotifier<bool> sendingOff = ValueNotifier(false);
  @override
  ValueNotifier<bool> get receivingOff => sendingOff;

  void dispose() {
    state.dispose();
    sendingOff.dispose();
  }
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
  setUpAll(() {
    registerFallbackValue(const TransferStarted());
    registerFallbackValue(swaps.SwapType.lightningToLiquid);
  });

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

  testWidgets(
    'Receive entry points respect apocalypse mode for Home, Bitcoin, and Liquid',
    (tester) async {
      final prev = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      addTearDown(() => SharedPreferencesAsyncPlatform.instance = prev);
      final home = OverviewHomeHarness();
      home.source.publish(
        snapshot(.ready, [homeWallet('btc', isDefault: true)]),
      );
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
      final apoc = _FakeApoc();
      final pa = _FakePa();
      final dr = PostApocalypseDefaultReceive(activeEnvironment: _Env());
      addTearDown(() {
        qa.close();
        apoc.dispose();
        pa.dispose();
        dr.dispose();
      });
      locator.pushNewScope();
      addTearDown(() async => locator.popScope());
      locator
        ..registerSingleton<OverviewHomeController>(home.controller)
        ..registerSingleton<Apocalypse>(apoc)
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
            name: 'receiveLightning',
            path: '/receive/lightning',
            builder: (_, s) => Text('Liquid:${s.extra != null}'),
          ),
          GoRoute(
            name: 'receiveLiquid',
            path: '/receive/liquid',
            builder: (_, s) => Text('Liquid:${s.extra != null}'),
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
              apocalypseLocalizationsDelegate,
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

      Future<void> checkRoute(
        Future<void> Function() act,
        String expected,
      ) async {
        await act();
        await pumpNav();
        expect(find.text(expected), findsOneWidget);
        router.pop();
        await pumpNav();
      }

      final btcTarget = (
        key: WalletKey(id: 'btc', network: BitcoinNetwork.regtest),
        scriptType: ScriptType.bip84,
        signsLocally: true,
      );
      final otherBtcTarget = (
        key: WalletKey(id: 'btc2', network: BitcoinNetwork.regtest),
        scriptType: ScriptType.bip84,
        signsLocally: false,
      );
      final liqTarget = (
        key: WalletKey(id: 'liq', network: LiquidNetwork.regtest),
        scriptType: ScriptType.bip84,
        signsLocally: true,
      );

      final ctx = tester.element(find.text('Receive'));

      apoc.sendingOff.value = true;
      await checkRoute(() => tester.tap(find.text('Receive')), 'Normal:true');
      expect(find.text('Receiving is off'), findsNothing);

      pa.activated.value = true;
      await dr.setEnabled(true);
      await checkRoute(() => tester.tap(find.text('Receive')), 'PA Receive');
      expect(find.text('Receiving is off'), findsNothing);

      openOverviewReceiveForTest(ctx, btcTarget);
      await pumpNav();
      expect(find.text('Receiving is off'), findsOneWidget);
      expect(
        find.text(
          'Apocalypse mode is on, so your other wallets can\'t receive: their coins could be stolen once quantum computers can break them. Only your Post-Apocalypse wallet can receive.',
        ),
        findsOneWidget,
      );
      expect(find.text('Receive to Post-Apocalypse'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
      expect(find.text('Normal:false'), findsNothing);
      await tester.tap(find.text('OK'));
      await pumpNav();
      expect(find.text('Receiving is off'), findsNothing);
      expect(find.text('PA Receive'), findsNothing);

      openOverviewReceiveForTest(ctx, btcTarget);
      await pumpNav();
      await tester.tap(find.text('Receive to Post-Apocalypse'));
      await pumpNav();
      expect(find.text('Receiving is off'), findsNothing);
      expect(find.text('PA Receive'), findsOneWidget);
      router.pop();
      await pumpNav();

      openOverviewReceiveForTest(ctx, otherBtcTarget);
      await pumpNav();
      expect(find.text('Receiving is off'), findsOneWidget);
      expect(find.text('Normal:false'), findsNothing);
      await tester.tap(find.text('OK'));
      await pumpNav();

      await checkRoute(
        () async => openOverviewReceiveForTest(ctx, liqTarget),
        'Liquid:true',
      );
      expect(find.text('Receiving is off'), findsNothing);

      apoc.sendingOff.value = false;
      await dr.setEnabled(false);
      await checkRoute(() => tester.tap(find.text('Receive')), 'Normal:true');
      await dr.setEnabled(true);
      await checkRoute(() => tester.tap(find.text('Receive')), 'PA Receive');
      await checkRoute(
        () async => openOverviewReceiveForTest(ctx, btcTarget),
        'Normal:false',
      );
      await checkRoute(
        () async => openOverviewReceiveForTest(ctx, liqTarget),
        'Liquid:true',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(home.close);
    },
  );

  testWidgets(
    'Wallet notice shows receiving-off copy for Bitcoin and sending-off copy for Liquid',
    (tester) async {
      final apoc = _FakeApoc()..sendingOff.value = true;
      final pa = _FakePa()..activated.value = true;
      addTearDown(() {
        apoc.dispose();
        pa.dispose();
      });
      locator.pushNewScope();
      addTearDown(() async => locator.popScope());
      locator
        ..registerSingleton<Apocalypse>(apoc)
        ..registerSingleton<PostApocalypse>(pa);

      final target = ValueNotifier<({Network network, BigInt balance})>((
        network: BitcoinNetwork.regtest,
        balance: BigInt.from(5000),
      ));
      addTearDown(target.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          locale: const Locale('en'),
          localizationsDelegates: [
            ...appLocalizationsDelegates,
            bullUiLocalizationsDelegate,
            apocalypseLocalizationsDelegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: target,
              builder: (context, value, _) =>
                  OverviewRouter.sendingOffNoticeForWallet(
                    context,
                    key: WalletKey(id: 'w', network: value.network),
                    signer: WalletSigner.local,
                    isDefault: true,
                    balanceSat: value.balance,
                  ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Sending and receiving are off. A quantum apocalypse was detected, so a payment from this wallet could be stolen, and coins it receives couldn\'t be spent safely. Move its coins to your Post-Apocalypse wallet.',
        ),
        findsOneWidget,
      );
      expect(find.text('Migrate wallet'), findsOneWidget);

      target.value = (
        network: LiquidNetwork.regtest,
        balance: BigInt.from(5000),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Sending is off. A quantum apocalypse was detected, so a payment from this wallet could be stolen.',
        ),
        findsOneWidget,
      );
      expect(find.text('Migrate wallet'), findsNothing);
    },
  );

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
          GoRoute(
            name: 'receiveBitcoin',
            path: '/receive/bitcoin',
            builder: (_, _) => const Scaffold(body: Text('Normal Receive')),
          ),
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
              apocalypseLocalizationsDelegate,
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
        await tester.runAsync(() async {
          await SharedPreferencesAsync().setBool('apocalypse.on', true);
          await locator<Apocalypse>().refresh();
        });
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

    testWidgets(
      'Other ways to receive opens receive when apocalypse mode is on and when off',
      (tester) async {
        await mountWalletPage(tester, balanceSat: 0);
        await tester.runAsync(
          () => locator<PostApocalypseDefaultReceive>().setEnabled(true),
        );
        Future<void> pumpNav() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump();
        }

        await tester.tap(find.text('Receive'));
        await pumpNav();

        final otherTile = find.text('Other ways to receive');
        expect(otherTile, findsOneWidget);

        await tester.runAsync(() async {
          await SharedPreferencesAsync().setBool('apocalypse.on', true);
          await locator<Apocalypse>().refresh();
        });
        await tester.pump();

        await tester.ensureVisible(otherTile);
        await tester.tap(otherTile);
        await pumpNav();

        expect(find.text('Receiving is off'), findsNothing);
        expect(find.text('Normal Receive'), findsOneWidget);
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await pumpNav();

        await tester.runAsync(() => locator<Apocalypse>().turnOff());
        await tester.pump();

        await tester.ensureVisible(otherTile);
        await tester.tap(otherTile);
        await pumpNav();
        expect(find.text('Normal Receive'), findsOneWidget);
        expect(find.text('Receiving is off'), findsNothing);
      },
    );
  });

  testWidgets(
    'Home Receive opens receive on Lightning and tapping Bitcoin shows Receiving is off when mode is on',
    (tester) async {
      final prevPrefs = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('pa_home_receive_'),
      );
      if (dir == null) throw StateError('temp dir unavailable');
      await tester.runAsync(
        () => Pricer.init(databasePath: '${dir.path}/pricer.sqlite'),
      );
      final priceApi = await tester.runAsync(FakePriceApi.start);
      final home = OverviewHomeHarness();
      home.source.publish(
        snapshot(.ready, [homeWallet('btc', isDefault: true)]),
      );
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
      final apoc = _FakeApoc()..sendingOff.value = true;
      final pa = _FakePa();
      final dr = PostApocalypseDefaultReceive(activeEnvironment: _Env());

      final payjoinPolicy = _PayjoinPolicyAccess();
      when(() => payjoinPolicy.watch())
          .thenAnswer((_) => Stream.value(Ok(PayjoinPolicy.defaults())));
      when(() => payjoinPolicy.load())
          .thenAnswer((_) async => Ok(PayjoinPolicy.defaults()));
      final routing = _SwapRouting();
      when(() => routing.resolveRoute())
          .thenAnswer((_) async => swaps.SwapRoute.boltz);
      final limits = _GetSwapLimitsAndFees();
      when(() => limits.execute(any())).thenAnswer(
        (_) async => const Ok((
          swaps.SwapLimits(min: 1000, max: 1000000),
          swaps.SwapFees(),
        )),
      );
      final transactions = _Transactions();
      when(
        () => transactions.watchWalletTransactionByAddress(
          walletId: any(named: 'walletId'),
          toAddress: any(named: 'toAddress'),
        ),
      ).thenAnswer((_) => const Stream.empty());
      final addressView = _AddressView();
      final labels = _Labels();
      when(() => labels.fetch(reference: any(named: 'reference')))
          .thenAnswer((_) async => const Ok(<Label>[]));
      final preferences = _Preferences();
      when(() => preferences.readActiveEnvironment())
          .thenAnswer((_) async => const Ok(Environment.regtest));
      when(() => preferences.fetch()).thenAnswer(
        (_) async => const Ok(
          SettingsEntity(
            environment: Environment.regtest,
            bitcoinUnit: BitcoinUnit.sats,
            currencyCode: 'CAD',
          ),
        ),
      );
      when(() => preferences.readShowPaymentAnimations())
          .thenAnswer((_) async => const Ok(true));
      final inventory = _Inventory();
      final liqWallet = walletRegistrationForTesting(
        id: 'liq-1',
        network: LiquidNetwork.regtest,
        isDefault: true,
        signer: WalletSigner.local,
      );
      when(() => inventory.walletsForNetwork(LiquidNetwork.regtest))
          .thenAnswer((_) async => Ok(walletSelectionForTesting([liqWallet])));

      locator.pushNewScope();
      locator
        ..registerSingleton<OverviewHomeController>(home.controller)
        ..registerSingleton<Apocalypse>(apoc)
        ..registerSingleton<PostApocalypse>(pa)
        ..registerSingleton<PostApocalypseDefaultReceive>(dr)
        ..registerSingleton<PayjoinReceiver>(_PayjoinReceiver())
        ..registerSingleton<PayjoinSender>(_PayjoinSender())
        ..registerSingleton<PayjoinSessions>(_PayjoinSessions())
        ..registerSingleton<PayjoinPolicyAccess>(payjoinPolicy)
        ..registerSingleton<swaps.SwapRouting>(routing)
        ..registerSingleton<swaps.BoltzSwaps>(_BoltzSwaps())
        ..registerSingleton<swaps.SwapWatcher>(_SwapWatcher())
        ..registerSingleton<swaps.WatchSwapUsecase>(_WatchSwapUsecase())
        ..registerSingleton<swaps.GetSwapLimitsAndFeesUsecase>(limits)
        ..registerSingleton<Transactions>(transactions)
        ..registerSingleton<ActiveEnvironmentReader>(preferences)
        ..registerSingleton<AddressView>(addressView)
        ..registerSingleton<Labels>(labels)
        ..registerSingleton<Preferences>(preferences);

      final receiveFeature = ReceiveFeature.mount(
        locator,
        rootNavigatorKey: GlobalKey<NavigatorState>(),
        inventory: inventory,
        loadWallet: (_) async => const Err(SyncNotFoundFailure()),
        readSigner: (_) async => const Ok(null),
        poll: (_, {required isActive}) async {},
        refreshAfterLightningPayment: () async {},
        orderSwaps: () => throw StateError('unused'),
        createOrder: ({required wallet, required amountSat, note}) =>
            throw StateError('unused'),
        setPayjoinEnabled: (_, {required requestConsent}) =>
            throw StateError('unused'),
        openHome: (_) {},
        openPayjoinSettings: (_) {},
        orderSwapUnderReview: (_) => const SizedBox.shrink(),
        bitcoinReceiveOff: apoc.receivingOff,
        onBitcoinReceiveOff: (context) =>
            unawaited(showApocalypseReceivingOffSheet(context)),
      );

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
          receiveFeature.route,
          GoRoute(
            name: PostApocalypseNavigation.receiveName,
            path: PostApocalypseNavigation.receivePath,
            builder: (_, _) => const Scaffold(body: Text('PA Receive')),
          ),
        ],
      );

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        await locator.popScope();
        await tester.runAsync(home.close);
        qa.close();
        apoc.dispose();
        pa.dispose();
        dr.dispose();
        await tester.runAsync(() async {
          await priceApi?.close();
          await dir.delete(recursive: true);
        });
        SharedPreferencesAsyncPlatform.instance = prevPrefs;
      });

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
              apocalypseLocalizationsDelegate,
              ReceiveLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.text('Receive'));
      await tester.pumpAndSettle();

      expect(router.state.matchedLocation, '/receive/lightning');
      expect(
        tester.widget<BullSegmented>(find.byType(BullSegmented)).initialValue,
        'Lightning',
      );
      expect(find.text('Receiving is off'), findsNothing);

      await tester.tap(find.text('Bitcoin'));
      await tester.pumpAndSettle();

      expect(find.text('Receiving is off'), findsOneWidget);
      expect(router.state.matchedLocation, '/receive/lightning');

      await tester.tap(find.text('Receive to Post-Apocalypse'));
      await tester.pumpAndSettle();
      expect(find.text('Receiving is off'), findsNothing);
      expect(find.text('PA Receive'), findsOneWidget);
    },
  );
}
