import 'dart:io';

import 'package:apocalypse/apocalypse.dart';
import 'package:bb_mobile/apocalypse_gate.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bull_exchange/bull_exchange.dart';
import 'package:bull_exchange/testing.dart' show ExchangePayoutWallets;
import 'package:bull_logger/bull_logger.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:fees/fees.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/lwk.dart' as lwk;
import 'package:rust_bindings/testing.dart' show BullSdk, BullSdkApi;
import 'package:secrets/custody.dart' show SeedReferences;
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart'
    show
        FakeSecureStoragePlatform,
        unlockedSessionAuthority,
        walletRegistrationForTesting,
        walletSelectionForTesting;
import 'package:settings/settings.dart';
import 'package:swaps/order_swaps.dart' show OrderSwaps;
import 'package:swaps/swaps.dart' show SwapStore;
import 'package:sync/sync.dart';
import 'package:sync/write.dart' show WalletNativeLifecycle;
import 'package:transactions/transactions.dart';

import 'support/inventory_fixture.dart';

class _MockApocalypse extends Mock implements Apocalypse {}

class _MockWalletInventory extends Mock implements WalletInventory {}

class _MockNativeLifecycle extends Mock implements WalletNativeLifecycle {}

class _MockSdkApi extends Mock implements BullSdkApi {}

class _MockSwapStore extends Mock implements SwapStore {}

class _MockOrderSwaps extends Mock implements OrderSwaps {}

class _MockSeedReferences extends Mock implements SeedReferences {}

class _MockReporter extends Mock implements LoggerReporter {}

class _MockOrders extends Mock implements ExchangeOrders {}

class _MockLimitOrders extends Mock implements ExchangeLimitOrders {}

class _MockPayjoinSessions extends Mock implements PayjoinSessions {}

class _MockPayjoinReceiver extends Mock implements PayjoinReceiver {}

class _MockPayjoinPolicyAccess extends Mock implements PayjoinPolicyAccess {}

class _MockPreferences extends Mock implements Preferences {}

class _MockDisplayPreferences extends Mock
    implements AmountDisplayPreferencesReader {}

class _MockFees extends Mock implements Fees {}

class _MockTransactions extends Mock implements Transactions {}

const _validMainnetBtc = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';
const _validMainnetLiquid =
    'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt24';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sdk = _MockSdkApi();
  setUpAll(() {
    BullSdk.initMock(api: sdk);
    registerFallbackValue(
      WalletKey(id: 'fallback', network: BitcoinNetwork.mainnet),
    );
  });
  tearDownAll(BullSdk.dispose);
  setUp(() {
    reset(sdk);
    when(
      () => sdk.lwkApiTypesAddressValidate(addressString: _validMainnetLiquid),
    ).thenAnswer((_) async => lwk.LiquidNetwork.mainnet);
  });

  group('ExchangePayoutWallets with real address validation', () {
    late _MockWalletInventory inventory;
    late _MockNativeLifecycle native;
    late WalletRegistration btcWallet;
    late WalletRegistration liquidWallet;

    setUp(() {
      inventory = _MockWalletInventory();
      native = _MockNativeLifecycle();
      btcWallet = walletRegistrationForTesting(
        id: 'w-btc',
        network: BitcoinNetwork.mainnet,
        isDefault: true,
        signer: WalletSigner.local,
      );
      liquidWallet = walletRegistrationForTesting(
        id: 'w-lq',
        network: LiquidNetwork.mainnet,
        isDefault: true,
        signer: WalletSigner.local,
      );
      when(() => inventory.readWallet('w-btc'))
          .thenAnswer((_) async => Ok(btcWallet));
      when(() => inventory.readWallet('w-lq'))
          .thenAnswer((_) async => Ok(liquidWallet));
    });

    test('blocks Bitcoin receive when receivingOff is true while Liquid receive continues to work', () async {
      final receivingOff = ValueNotifier<bool>(false);
      addTearDown(receivingOff.dispose);
      when(
        () => native.receive(
          WalletKey(id: 'w-btc', network: BitcoinNetwork.mainnet),
          advance: false,
        ),
      ).thenAnswer(
        (_) async => const Ok((address: _validMainnetBtc, index: 0)),
      );
      when(
        () => native.receive(
          WalletKey(id: 'w-lq', network: LiquidNetwork.mainnet),
          advance: false,
        ),
      ).thenAnswer(
        (_) async => const Ok((address: _validMainnetLiquid, index: 0)),
      );

      final payouts = ExchangePayoutWallets(
        inventory,
        native,
        receivingOff: receivingOff,
      );

      expect(
        await payouts.receive(btcWallet, advance: false),
        _validMainnetBtc,
      );
      expect(
        await payouts.receive(liquidWallet, advance: false),
        _validMainnetLiquid,
      );

      receivingOff.value = true;

      expect(await payouts.receive(btcWallet, advance: false), isNull);
      expect(
        await payouts.receive(liquidWallet, advance: false),
        _validMainnetLiquid,
      );
      verify(
        () => native.receive(
          WalletKey(id: 'w-btc', network: BitcoinNetwork.mainnet),
          advance: false,
        ),
      ).called(1);
      verify(
        () => native.receive(
          WalletKey(id: 'w-lq', network: LiquidNetwork.mainnet),
          advance: false,
        ),
      ).called(2);
    });

    test('stops Bitcoin receive immediately if receivingOff flips true during busy backoff', () async {
      final receivingOff = ValueNotifier<bool>(false);
      addTearDown(receivingOff.dispose);
      when(
        () => native.receive(
          WalletKey(id: 'w-btc', network: BitcoinNetwork.mainnet),
          advance: false,
        ),
      ).thenAnswer((_) async {
        receivingOff.value = true;
        return const Err(SyncBusyFailure());
      });

      final payouts = ExchangePayoutWallets(
        inventory,
        native,
        receivingOff: receivingOff,
      );

      expect(await payouts.receive(btcWallet, advance: false), isNull);
      verify(
        () => native.receive(
          WalletKey(id: 'w-btc', network: BitcoinNetwork.mainnet),
          advance: false,
        ),
      ).called(1);
    });
  });

  group('Settings wallet details address list gate', () {
    const btcId = 'wpkh([aabbccdd/84h/0h/0h])';
    const lqId = 'elwpkh([aabbccdd/84h/1776h/0h])';

    late Directory dir;
    late InventoryFixture fixture;
    late ValueNotifier<bool> receivingOff;
    late GetIt services;
    late SettingsLocalizations settingsLoc;

    setUp(() async {
      FakeSecureStoragePlatform().install();
      dir = await Directory.systemTemp.createTemp('wallet-details-gate-');
      await initializeLogging(directory: dir, reporter: _MockReporter());
      fixture = await InventoryFixture.open(dir, withSignerDevices: true);
      await fixture.addPublicWallet(id: btcId, network: 'bitcoinMainnet');
      await fixture.addPublicWallet(id: lqId, network: 'liquidMainnet');

      receivingOff = ValueNotifier<bool>(false);
      services = GetIt.asNewInstance();
      final apocalypse = _MockApocalypse();
      when(() => apocalypse.receivingOff).thenReturn(receivingOff);
      services.registerSingleton<Apocalypse>(apocalypse);
      settingsLoc = await SettingsLocalizations.delegate.load(
        const Locale('en'),
      );
    });

    tearDown(() async {
      await log.flush();
      await services.reset();
      receivingOff.dispose();
      await fixture.close();
      await dir.delete(recursive: true);
    });

    Future<GoRouter> mountWallet(WidgetTester tester, String walletId) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final devices = fixture.signerDevices;
      if (devices == null) throw StateError('Expected SignerDevices');

      final router = GoRouter(
        initialLocation:
            '/settings/wallet-details/${Uri.encodeComponent(walletId)}',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (_, _) => const SizedBox.shrink(),
            routes: [
              SettingsFeature.walletDetails(
                inventory: fixture.inventory,
                devices: devices,
                native: _MockNativeLifecycle(),
                swaps: _MockSwapStore(),
                orders: _MockOrderSwaps(),
                references: _MockSeedReferences(),
                secrets: Secrets(
                  authority: unlockedSessionAuthority(),
                  scratchDirectory: () async => dir.path,
                ),
                discover: (_) async => const Ok(null),
                onDeleted: (_) {},
                guardAddresses: (context, network, open) => unlessReceivingOff(
                  context,
                  open,
                  network: network,
                  services: services,
                ),
              ),
              GoRoute(
                name: 'walletAddresses',
                path: 'wallet-details/:walletId/addresses',
                builder: (_, state) => Scaffold(
                  body: Text('Addresses:${state.pathParameters['walletId']}'),
                ),
              ),
            ],
          ),
          GoRoute(
            name: PostApocalypseNavigation.receiveName,
            path: PostApocalypseNavigation.receivePath,
            builder: (_, _) => const Scaffold(body: Text('PA Receive')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: const [
            apocalypseLocalizationsDelegate,
            ...bullUiLocalizationsDelegates,
            ...SettingsLocalizations.localizationsDelegates,
          ],
          supportedLocales: SettingsLocalizations.supportedLocales,
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.pump();
        if (find.byType(ListView).evaluate().isNotEmpty) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();
      return router;
    }

    Future<void> tapAddresses(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        find.text(settingsLoc.addressViewAddressesTitle),
        100,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(settingsLoc.addressViewAddressesTitle));
      await tester.pumpAndSettle();
    }

    testWidgets('mode off + Bitcoin wallet opens Addresses', (tester) async {
      receivingOff.value = false;
      await mountWallet(tester, btcId);
      await tapAddresses(tester);

      expect(find.text('Addresses:$btcId'), findsOneWidget);
      expect(find.text('Receiving is off'), findsNothing);
    });

    testWidgets('mode off + Liquid wallet opens Addresses', (tester) async {
      receivingOff.value = false;
      await mountWallet(tester, lqId);
      await tapAddresses(tester);

      expect(find.text('Addresses:$lqId'), findsOneWidget);
      expect(find.text('Receiving is off'), findsNothing);
    });

    testWidgets('mode on + Liquid wallet opens Addresses', (tester) async {
      receivingOff.value = true;
      await mountWallet(tester, lqId);
      await tapAddresses(tester);

      expect(find.text('Addresses:$lqId'), findsOneWidget);
      expect(find.text('Receiving is off'), findsNothing);
    });

    testWidgets(
      'mode on + Bitcoin wallet shows Receiving is off sheet, OK dismisses, and Receive to Post-Apocalypse opens PA receive',
      (tester) async {
        receivingOff.value = true;
        await mountWallet(tester, btcId);
        await tapAddresses(tester);

        expect(find.text('Receiving is off'), findsOneWidget);
        expect(find.text('Addresses:$btcId'), findsNothing);

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.text('Receiving is off'), findsNothing);
        expect(find.text('Addresses:$btcId'), findsNothing);

        await tapAddresses(tester);
        expect(find.text('Receiving is off'), findsOneWidget);

        await tester.tap(find.text('Receive to Post-Apocalypse'));
        await tester.pumpAndSettle();
        expect(find.text('Receiving is off'), findsNothing);
        expect(find.text('PA Receive'), findsOneWidget);
      },
    );
  });

  group('Mounted BullExchangeFeature routes forward receivingOff', () {
    const session = ExchangeSession(
      environment: ExchangeEnvironment.mainnet,
      epoch: 1,
      sessionId: 'exchange-route-gate',
    );
    const summary = UserSummary(
      userNumber: 7,
      groups: ['KYC_IDENTITY_VERIFIED'],
      profile: UserProfile(firstName: 'Ada', lastName: 'Lovelace'),
      email: 'ada@example.com',
      balances: [UserBalance(amount: 500, currencyCode: 'CAD')],
      currency: 'CAD',
      dca: UserDca(isActive: false),
      autoBuy: UserAutoBuy(isActive: false, addresses: UserAutoBuyAddresses()),
      payjoinReceiveEnabled: true,
    );

    late _MockWalletInventory inventory;
    late _MockNativeLifecycle native;
    late _MockLimitOrders limitOrders;
    late _MockPayjoinPolicyAccess payjoinPolicy;
    late _MockDisplayPreferences displayPreferences;
    late WalletRegistration btcWallet;
    late WalletRegistration liquidWallet;

    setUp(() {
      registerFallbackValue(BitcoinNetwork.mainnet);
      inventory = _MockWalletInventory();
      native = _MockNativeLifecycle();
      limitOrders = _MockLimitOrders();
      payjoinPolicy = _MockPayjoinPolicyAccess();
      displayPreferences = _MockDisplayPreferences();
      btcWallet = walletRegistrationForTesting(
        id: 'w-btc',
        network: BitcoinNetwork.mainnet,
        label: 'Savings',
        isDefault: true,
        signer: WalletSigner.local,
      );
      liquidWallet = walletRegistrationForTesting(
        id: 'w-lq',
        network: LiquidNetwork.mainnet,
        label: 'Liquid Wallet',
        isDefault: true,
        signer: WalletSigner.local,
      );
      when(() => limitOrders.getRate('CAD')).thenAnswer(
        (_) async => Ok(
          LimitOrderRate(
            currencyCode: 'CAD',
            indexPrice: 100000,
            userPrice: 100000,
          ),
        ),
      );
      when(payjoinPolicy.load)
          .thenAnswer((_) async => const Err(PayjoinUnavailableFailure()));
      when(displayPreferences.watchDisplayPreferences)
          .thenAnswer((_) => const Stream.empty());
    });

    Future<void> settleAsync() async {
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    testWidgets(
      'mounted Buy route hides Bitcoin wallet and renders external address UI when receivingOff is true',
      (tester) async {
        when(() => inventory.walletsForNetwork(any())).thenAnswer((inv) async {
          final network = inv.positionalArguments.first as Network;
          return switch (network) {
            BitcoinNetwork.mainnet => Ok(
              walletSelectionForTesting([btcWallet]),
            ),
            _ => Ok(walletSelectionForTesting(const [])),
          };
        });

        final exchange = exchangeForTesting(
          orders: (_) => _MockOrders(),
          limitOrders: limitOrders,
          getUserSummary: (_) async => const Ok(summary),
          access: fixedAccessForTesting(const ExchangeAccessSignedIn(session)),
        );
        final receivingOff = ValueNotifier<bool>(true);
        addTearDown(receivingOff.dispose);

        final feature = BullExchangeFeature.mount(
          exchange: () => exchange,
          preferences: _MockPreferences.new,
          isSuperuser: (_) => false,
          homePath: '/',
          onExit: (_) {},
          onOpenSettings: (_) {},
          quickActions: (_) => const SizedBox.shrink(),
          brandAssetPath: '',
          settingsAssetPath: '',
          receivingOff: () => receivingOff,
          purchases: (
            displayPreferences: () => displayPreferences,
            inventory: () => inventory,
            native: () => native,
            fees: _MockFees.new,
            payjoinSessions: _MockPayjoinSessions.new,
            payjoinReceiver: _MockPayjoinReceiver.new,
            payjoinPolicy: () => payjoinPolicy,
            pollWallet: (_) async {},
            transactions: _MockTransactions.new,
            bitcoinAsset: '',
            onClose: (_) {},
          ),
        );
        final router = GoRouter(
          initialLocation: BuyRoute.buy.path,
          routes: feature.buyRoutes,
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          MaterialApp.router(
            routerConfig: router,
            theme: ThemeData(extensions: testBullExtensions),
            localizationsDelegates: const [
              ...bullUiLocalizationsDelegates,
              ...appLocalizationsDelegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
          ),
        );
        await tester.runAsync(settleAsync);
        await tester.pumpAndSettle();

        final labels = ExchangeLocalizations.of(
          tester.element(find.byType(Scaffold).last),
        );
        expect(find.text(labels.buyConfirmExternalWallet), findsOneWidget);
        expect(find.text(labels.buyEnterBitcoinAddress), findsOneWidget);
        expect(find.text('Savings'), findsNothing);
      },
    );

    testWidgets(
      'mounted Limit Order creation route excludes Bitcoin wallet and keeps Liquid when receivingOff is true',
      (tester) async {
        when(() => inventory.walletsForNetwork(any())).thenAnswer((inv) async {
          final network = inv.positionalArguments.first as Network;
          return switch (network) {
            BitcoinNetwork.mainnet => Ok(
              walletSelectionForTesting([btcWallet]),
            ),
            LiquidNetwork.mainnet => Ok(
              walletSelectionForTesting([liquidWallet]),
            ),
            _ => Ok(walletSelectionForTesting(const [])),
          };
        });

        final exchange = exchangeForTesting(
          limitOrders: limitOrders,
          getUserSummary: (_) async => const Ok(summary),
          getDefaultWallets: () async => const Ok(DefaultWallets()),
          access: fixedAccessForTesting(const ExchangeAccessSignedIn(session)),
        );
        final receivingOff = ValueNotifier<bool>(true);
        addTearDown(receivingOff.dispose);

        final feature = BullExchangeFeature.mount(
          exchange: () => exchange,
          preferences: _MockPreferences.new,
          isSuperuser: (_) => false,
          homePath: '/',
          onExit: (_) {},
          onOpenSettings: (_) {},
          quickActions: (_) => const SizedBox.shrink(),
          brandAssetPath: '',
          settingsAssetPath: '',
          receivingOff: () => receivingOff,
          purchases: (
            displayPreferences: () => displayPreferences,
            inventory: () => inventory,
            native: () => native,
            fees: _MockFees.new,
            payjoinSessions: _MockPayjoinSessions.new,
            payjoinReceiver: _MockPayjoinReceiver.new,
            payjoinPolicy: () => payjoinPolicy,
            pollWallet: (_) async {},
            transactions: _MockTransactions.new,
            bitcoinAsset: '',
            onClose: (_) {},
          ),
        );
        final createRoute = feature.limitOrderCreate;
        if (createRoute == null) throw StateError('Expected limitOrderCreate');

        final router = GoRouter(
          initialLocation: LimitOrdersNavigation.createPath,
          routes: [createRoute],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          MaterialApp.router(
            routerConfig: router,
            theme: ThemeData(extensions: testBullExtensions),
            localizationsDelegates: const [
              ...bullUiLocalizationsDelegates,
              ...appLocalizationsDelegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
          ),
        );
        await tester.runAsync(settleAsync);
        await tester.pumpAndSettle();

        final labels = ExchangeLocalizations.of(
          tester.element(find.byType(Scaffold).last),
        );
        await tester.tap(find.text(labels.continueButton));
        await tester.runAsync(settleAsync);
        await tester.pumpAndSettle();

        await tester.tap(find.text(labels.continueButton));
        await tester.runAsync(settleAsync);
        await tester.pumpAndSettle();

        expect(find.text('Liquid Wallet'), findsOneWidget);
        expect(find.text('Savings'), findsNothing);
      },
    );
  });
}
