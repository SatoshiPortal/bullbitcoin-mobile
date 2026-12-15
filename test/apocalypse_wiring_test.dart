import 'dart:async';
import 'dart:io';

import 'package:announcements/setup.dart'
    show AnnouncementDismissals, Dismissal;
import 'package:apocalypse/apocalypse.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bb_mobile/locator.dart';
import 'package:bb_mobile/router.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:bull_exchange/bull_exchange.dart'
    show BuyRoute, ExchangeLocalizations;
import 'package:bull_pricer/bull_pricer.dart';
import 'package:bull_pricer/testing.dart';
import 'package:bull_quick_actions/bull_quick_actions.dart';
import 'package:bull_tor/tor_adapter.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:drift/native.dart';
import 'package:electrum/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/setup.dart' show ExchangeAccessLifecycle;
import 'package:exchange/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:labels/testing.dart';
import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:material_ui/material_ui.dart';
import 'package:mempool/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/setup.dart';
import 'package:preferences/preferences.dart' hide Language;
import 'package:preferences/testing.dart';
import 'package:primitives/primitives.dart';
import 'package:receive/routes.dart';
import 'package:receive/setup.dart' show ReceiveLocalizations;
import 'package:rust_bindings/testing.dart' show BullSdk;
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart';
import 'package:secrets/testing.dart';
import 'package:send/send.dart' show Consolidation;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:swap_feature/swap_feature.dart';
import 'package:sync/sync.dart';
import 'package:sync/write.dart' show ElectrumSync;

import '../packages/electrum/test/electrum_test_database.dart';
import 'support/inventory_fixture.dart';
import 'support/owner_databases.dart';
import 'support/preferences_database.dart';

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

class _MockAnnouncementDismissals extends Mock
    implements AnnouncementDismissals {}

class _MockConsolidation extends Mock implements Consolidation {}

class _MockOrders extends Mock implements ExchangeOrders {}

class _MockLimitOrders extends Mock implements ExchangeLimitOrders {}

final class _ReadyAccess extends Fake implements ExchangeAccessLifecycle {
  @override
  final ExchangeAccess current;

  _ReadyAccess(this.current);

  @override
  ExchangeSession? get session => current.signedInSession;

  @override
  Stream<ExchangeAccess> watch() => Stream.value(current);

  @override
  Future<Result<ExchangeAvailability, ExchangeFailure>>
  tradingAvailability() async => const Ok(ExchangeAvailability.ready);

  @override
  Future<Result<void, ExchangeFailure>> resolve() async => const Ok(null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BullSdk.init);
  tearDownAll(BullSdk.dispose);
  PackageInfo.setMockInitialValues(
    appName: 'Bull Bitcoin',
    packageName: 'com.bullbitcoin.mobile',
    version: '6.13.0',
    buildNumber: '200',
    buildSignature: '',
  );

  testWidgets(
    'preparation wires receive bitcoinReceiveOff, exchange receivingOff and autoswap watcher receivingOff to true, and false when off',
    (tester) async {
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('apoc_wiring_'),
      );
      if (dir == null) throw StateError('temp dir unavailable');
      final prevPaths = PathProviderPlatform.instance;
      final prevPrefs = SharedPreferencesAsyncPlatform.instance;
      final prevPrint = debugPrint;
      PathProviderPlatform.instance = _Paths(dir.path);
      FakeSecureStoragePlatform().install();
      SharedPreferences.setMockInitialValues({});
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();

      final printed = <String>[];
      debugPrint = (message, {wrapWidth}) {
        if (message != null) printed.add(message);
      };

      await tester.runAsync(
        () => Pricer.init(databasePath: '${dir.path}/pricer.sqlite'),
      );
      final priceApi = await tester.runAsync(FakePriceApi.start);
      final db = SqliteDatabase(NativeDatabase.memory());
      final edb = ElectrumTestDatabase(NativeDatabase.memory());
      PreferencesDatabase? prefsDb;
      GoRouter? router;

      await locator.pushNewScopeAsync();
      registerTestOwnerDatabases(locator);
      final inv = await tester.runAsync(
        () => InventoryFixture.compose(dir, locator),
      );
      if (inv == null) throw StateError('inventory unavailable');
      locator.registerSingleton<TorNativeInitializer>(_NativeTor());

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        router?.dispose();
        debugPrint = prevPrint;
        await tester.runAsync(() async {
          await locator.popScope();
          await inv.close();
          await prefsDb?.close();
          await edb.close();
          await db.close();
          await priceApi?.close();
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

      const session = ExchangeSession(
        environment: ExchangeEnvironment.mainnet,
        epoch: 1,
        sessionId: 'apoc-wiring',
      );
      const summary = UserSummary(
        userNumber: 7,
        groups: ['KYC_IDENTITY_VERIFIED'],
        profile: UserProfile(firstName: 'Ada', lastName: 'Lovelace'),
        email: 'ada@example.com',
        balances: [UserBalance(amount: 500, currencyCode: 'CAD')],
        currency: 'CAD',
        dca: UserDca(isActive: false),
        autoBuy: UserAutoBuy(
          isActive: false,
          addresses: UserAutoBuyAddresses(),
        ),
        payjoinReceiveEnabled: true,
      );
      final limitOrders = _MockLimitOrders();
      when(() => limitOrders.getRate('CAD')).thenAnswer(
        (_) async => Ok(
          LimitOrderRate(
            currencyCode: 'CAD',
            indexPrice: 100000,
            userPrice: 100000,
          ),
        ),
      );
      final exchange = exchangeForTesting(
        orders: (_) => _MockOrders(),
        limitOrders: limitOrders,
        getAccount: (_) async => const Ok(summary),
        getUserSummary: (_) async => const Ok(summary),
        listAnnouncements: (_) async => const Ok(<Announcement>[]),
        getDefaultWallets: () async => const Ok(DefaultWallets()),
        chat: (
          getMessages: ({page, pageSize}) =>
              throw StateError('Unexpected chat history request'),
          sendMessage: ({required text, attachments}) =>
              throw StateError('Unexpected chat send'),
          getAttachment: (_) =>
              throw StateError('Unexpected chat attachment request'),
          getUnreadCount: (_) async => const ReadGot(0),
          markAllRead: (_) => throw StateError('Unexpected chat mark read'),
        ),
        access: _ReadyAccess(const ExchangeAccessSignedIn(session)),
      );
      final announcements = _MockAnnouncementDismissals();
      when(announcements.read).thenAnswer((_) async => const Ok(<Dismissal>[]));

      await tester.runAsync(() async {
        await locator.unregister<Exchange>();
        locator
          ..registerSingleton<Exchange>(exchange)
          ..registerSingleton<AnnouncementDismissals>(announcements);
        await AppLocator.setupRecoverBull(locator);
      });

      late String btcId;
      late String liqId;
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
        expect(
          await inv.inventory.registerWallet(
            RegisteredWallet(
              id: 'wpkh([$fp/84h/0h/0h]):mainnet',
              secretFingerprint: fp,
              masterFingerprint: fp,
              signer: 'local',
              network: 'bitcoinMainnet',
              xpub: 'xpub',
              externalDescriptor: 'wpkh([$fp/84h/0h/0h]xpub/0/*)',
              internalDescriptor: 'wpkh([$fp/84h/0h/0h]xpub/1/*)',
              label: 'Savings',
              birthday: null,
              isDefault: true,
            ),
          ),
          isA<Ok>(),
        );
        liqId = 'elwpkh([$fp/84h/1h/0h]):regtest';
        expect(
          await inv.inventory.registerWallet(
            RegisteredWallet(
              id: liqId,
              secretFingerprint: fp,
              masterFingerprint: fp,
              signer: 'local',
              network: 'liquidRegtest',
              xpub: 'vpub',
              externalDescriptor:
                  'ct(slip77(00),elwpkh([$fp/84h/1h/0h]vpub/0/*))',
              internalDescriptor:
                  'ct(slip77(00),elwpkh([$fp/84h/1h/0h]vpub/1/*))',
              label: null,
              birthday: null,
              isDefault: true,
            ),
          ),
          isA<Ok>(),
        );
        expect(await locator<PostApocalypse>().activate(), isA<Ok>());
      });

      final liquidDescriptor = LiquidWalletDescriptor(
        key: WalletKey(id: liqId, network: LiquidNetwork.regtest),
        scriptType: ScriptType.bip84,
        origin: 'test',
        combinedCtDescriptor:
            'ct(slip77(00),elwpkh([01234567/84h/1h/0h]vpub/0/*))',
      );
      locator<SwapFeature>().start(watchOrders: false, watchAutoswap: true);

      router = AppRouter.router;
      router.go('/ark');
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
            RepositoryProvider<Consolidation>.value(
              value: _MockConsolidation(),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            theme: AppTheme.themeData(AppThemeType.light),
            locale: const Locale('en'),
            localizationsDelegates: [
              ...appLocalizationsDelegates,
              ...bullUiLocalizationsDelegates,
              QuickActionsLocalizations.delegate,
              apocalypseLocalizationsDelegate,
              ReceiveLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      Future<void> triggerLiquidSync({bool expectLog = false}) async {
        await tester.runAsync(
          () => locator<ElectrumSync>().execute(liquidDescriptor),
        );
        if (!expectLog) {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          return;
        }
        final clock = Stopwatch()..start();
        while (!printed.any((l) => l.contains('[Autoswap]')) &&
            clock.elapsed < const Duration(seconds: 5)) {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
      }

      // Preparation on: receivingOff is true, sendingOff is false.
      await tester.runAsync(() => locator<Apocalypse>().turnOn());
      expect(locator<Apocalypse>().state.value.preparing, isTrue);
      expect(locator<Apocalypse>().sendingOff.value, isFalse);
      expect(locator<Apocalypse>().receivingOff.value, isTrue);

      // 1. AutoswapWatcher reads receivingOff == true and skips execution.
      printed.clear();
      await triggerLiquidSync();
      expect(printed.any((l) => l.contains('[Autoswap]')), isFalse);

      // 2. ReceiveFeature reads bitcoinReceiveOff == true and opens Lightning.
      final arkCtx = AppRouter.rootNavigatorKey.currentContext;
      if (arkCtx == null) fail('Missing root navigator context');
      unawaited(ReceiveNavigation.open<void>(arkCtx));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(router.state.matchedLocation, '/receive/lightning');

      // 3. Exchange reads receivingOff == true and hides Bitcoin wallet.
      router.go(BuyRoute.buy.path);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      final buyLabelsPrep = ExchangeLocalizations.of(
        tester.element(find.byType(Scaffold).last),
      );
      expect(find.text(buyLabelsPrep.buyConfirmExternalWallet), findsOneWidget);
      expect(find.textContaining('Secure Bitcoin'), findsNothing);

      // Switch off: receivingOff becomes false.
      await tester.runAsync(() => locator<Apocalypse>().turnOff());
      expect(locator<Apocalypse>().receivingOff.value, isFalse);

      // 1. AutoswapWatcher reads receivingOff == false and runs autoswap.
      printed.clear();
      await triggerLiquidSync(expectLog: true);
      expect(printed.any((l) => l.contains('[Autoswap]')), isTrue);

      // 2. ReceiveFeature reads bitcoinReceiveOff == false and opens Bitcoin.
      router.go('/ark');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final nextCtx = AppRouter.rootNavigatorKey.currentContext;
      if (nextCtx == null) fail('Missing root navigator context');
      unawaited(ReceiveNavigation.open<void>(nextCtx));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(router.state.matchedLocation, '/receive/bitcoin');

      // 3. Exchange reads receivingOff == false and shows Bitcoin wallet.
      router.go('/ark');
      await tester.pump();
      router.go(BuyRoute.buy.path);
      final buyClock = Stopwatch()..start();
      while (find.textContaining('Secure Bitcoin').evaluate().isEmpty &&
          buyClock.elapsed < const Duration(seconds: 5)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.textContaining('Secure Bitcoin'), findsOneWidget);
    },
  );
}
