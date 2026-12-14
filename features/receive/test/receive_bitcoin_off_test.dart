import 'dart:async';
import 'dart:io';

import 'package:address_view/address_view.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_pricer/bull_pricer.dart';
import 'package:bull_pricer/testing.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart' show ReceiveNetworkPage;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:receive/routes.dart';
import 'package:receive/setup.dart';
import 'package:receive/src/receive_router.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:swaps/swaps.dart' as swaps;
import 'package:sync/sync.dart' show SyncNotFoundFailure;
import 'package:transactions/transactions.dart';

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

void main() {
  late Directory tempDir;
  late FakePriceApi priceApi;

  setUpAll(() async {
    registerFallbackValue(swaps.SwapType.lightningToLiquid);
    tempDir = await Directory.systemTemp.createTemp('receive_btc_off_');
    await Pricer.init(databasePath: '${tempDir.path}/pricer.sqlite');
    priceApi = await FakePriceApi.start();
  });

  tearDownAll(() async {
    await priceApi.close();
    await tempDir.delete(recursive: true);
  });

  Future<
    ({
      GoRouter router,
      ValueNotifier<bool> off,
      List<BuildContext> offCalls,
      _AddressView addressView,
      _Preferences preferences,
    })
  >
  mountApp(
    WidgetTester tester, {
    required bool initialOff,
    bool envFails = false,
  }) async {
    final services = GetIt.asNewInstance();
    final off = ValueNotifier<bool>(initialOff);
    final offCalls = <BuildContext>[];
    final root = GlobalKey<NavigatorState>();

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
    final now = DateTime.utc(2026);
    when(
      () => addressView.receiveAddress(
        walletId: 'btc-1',
        advance: any(named: 'advance'),
      ),
    ).thenAnswer(
      (_) async => Ok(
        WalletAddress(
          walletId: 'btc-1',
          index: 0,
          address: 'bcrt1qbtcaddress',
          createdAt: now,
          updatedAt: now,
        ),
      ),
    );
    when(
      () => addressView.receiveAddress(
        walletId: 'liq-1',
        advance: any(named: 'advance'),
      ),
    ).thenAnswer(
      (_) async => Ok(
        WalletAddress(
          walletId: 'liq-1',
          index: 0,
          address: 'el1qqliquidaddress',
          createdAt: now,
          updatedAt: now,
        ),
      ),
    );

    final labels = _Labels();
    when(() => labels.fetch(reference: any(named: 'reference')))
        .thenAnswer((_) async => const Ok(<Label>[]));

    final preferences = _Preferences();
    when(() => preferences.readActiveEnvironment()).thenAnswer(
      (_) async => envFails
          ? const Err(PreferencesReadFailure('env unavailable'))
          : const Ok(Environment.regtest),
    );
    when(() => preferences.fetch()).thenAnswer(
      (_) async => const Ok(
        SettingsEntity(
          environment: Environment.regtest,
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'USD',
        ),
      ),
    );
    when(() => preferences.readShowPaymentAnimations())
        .thenAnswer((_) async => const Ok(true));

    final inventory = _Inventory();
    final btcWallet = walletRegistrationForTesting(
      id: 'btc-1',
      network: BitcoinNetwork.regtest,
      isDefault: true,
      signer: WalletSigner.local,
    );
    final liqWallet = walletRegistrationForTesting(
      id: 'liq-1',
      network: LiquidNetwork.regtest,
      isDefault: true,
      signer: WalletSigner.local,
    );
    when(() => inventory.walletsForNetwork(BitcoinNetwork.regtest))
        .thenAnswer((_) async => Ok(walletSelectionForTesting([btcWallet])));
    when(() => inventory.walletsForNetwork(LiquidNetwork.regtest))
        .thenAnswer((_) async => Ok(walletSelectionForTesting([liqWallet])));

    services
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

    final feature = ReceiveFeature.mount(
      services,
      rootNavigatorKey: root,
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
      bitcoinReceiveOff: off,
      onBitcoinReceiveOff: offCalls.add,
    );

    final router = GoRouter(
      navigatorKey: root,
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (context, _) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () =>
                    unawaited(ReceiveNavigation.open<void>(context)),
                child: const Text('Open Receive'),
              ),
            ),
          ),
        ),
        feature.route,
      ],
    );

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      off.dispose();
      await services.reset();
    });

    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ReceiveLocalizations.delegate,
        ],
        supportedLocales: ReceiveLocalizations.supportedLocales,
      ),
    );
    await tester.pumpAndSettle();

    return (
      router: router,
      off: off,
      offCalls: offCalls,
      addressView: addressView,
      preferences: preferences,
    );
  }

  void expectSelectedTab(WidgetTester tester, String selectedLabel) {
    final page = tester.widget<ReceiveNetworkPage>(
      find.byType(ReceiveNetworkPage),
    );
    expect(page.selectedLabel, selectedLabel);

    final segmented = tester.widget<BullSegmented>(find.byType(BullSegmented));
    expect(segmented.initialValue, selectedLabel);

    final selectedText = tester.widget<Text>(find.text(selectedLabel));
    final btcText = tester.widget<Text>(find.text('Bitcoin'));
    expect(selectedText.style?.fontWeight, isNot(FontWeight.w400));
    if (selectedLabel != 'Bitcoin') {
      expect(btcText.style?.fontWeight, FontWeight.w400);
    }

    final semantics = tester.getSemantics(find.bySemanticsLabel(selectedLabel));
    expect(
      semantics,
      matchesSemantics(
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasSelectedState: true,
        isSelected: true,
        isFocusable: true,
        isInMutuallyExclusiveGroup: true,
        label: selectedLabel,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    if (selectedLabel != 'Bitcoin') {
      final btcSemantics = tester.getSemantics(
        find.bySemanticsLabel('Bitcoin'),
      );
      expect(
        btcSemantics,
        matchesSemantics(
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasSelectedState: true,
          isSelected: false,
          isFocusable: true,
          isInMutuallyExclusiveGroup: true,
          label: 'Bitcoin',
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
    }
  }

  testWidgets(
    'with bitcoinReceiveOff true, no-wallet receive starts on Lightning, blocks Bitcoin tap visually and semantically, and switches to Liquid',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final ctx = await mountApp(tester, initialOff: true);
        await tester.tap(find.text('Open Receive'));
        await tester.pumpAndSettle();

        expect(
          ctx.router.state.matchedLocation,
          ReceiveRoute.receiveLightning.path,
        );
        expect(find.text('bcrt1qbtcaddress'), findsNothing);
        verifyNever(
          () => ctx.addressView.receiveAddress(
            walletId: 'btc-1',
            advance: any(named: 'advance'),
          ),
        );
        expectSelectedTab(tester, 'Lightning');

        await tester.tap(find.text('Bitcoin'));
        await tester.pumpAndSettle();

        expect(ctx.offCalls, hasLength(1));
        expect(
          ctx.router.state.matchedLocation,
          ReceiveRoute.receiveLightning.path,
        );
        verifyNever(
          () => ctx.addressView.receiveAddress(
            walletId: 'btc-1',
            advance: any(named: 'advance'),
          ),
        );
        expectSelectedTab(tester, 'Lightning');

        await tester.tap(find.text('Liquid'));
        await tester.pumpAndSettle();

        expect(
          ctx.router.state.matchedLocation,
          ReceiveRoute.receiveLiquid.path,
        );
        expect(find.text('el1qqliquidaddress'), findsOneWidget);
        expectSelectedTab(tester, 'Liquid');

        await tester.tap(find.text('Bitcoin'));
        await tester.pumpAndSettle();

        expect(ctx.offCalls, hasLength(2));
        expect(
          ctx.router.state.matchedLocation,
          ReceiveRoute.receiveLiquid.path,
        );
        expectSelectedTab(tester, 'Liquid');
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'with bitcoinReceiveOff false, no-wallet receive starts on Bitcoin and tapping Bitcoin works as before',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final ctx = await mountApp(tester, initialOff: false);
        await tester.tap(find.text('Open Receive'));
        await tester.pumpAndSettle();

        expect(
          ctx.router.state.matchedLocation,
          ReceiveRoute.receiveBitcoin.path,
        );
        expect(find.text('bcrt1qbtcaddress'), findsOneWidget);
        expectSelectedTab(tester, 'Bitcoin');

        await tester.tap(find.text('Lightning'));
        await tester.pumpAndSettle();
        expect(
          ctx.router.state.matchedLocation,
          ReceiveRoute.receiveLightning.path,
        );
        expectSelectedTab(tester, 'Lightning');

        await tester.tap(find.text('Bitcoin'));
        await tester.pumpAndSettle();

        expect(ctx.offCalls, isEmpty);
        expect(
          ctx.router.state.matchedLocation,
          ReceiveRoute.receiveBitcoin.path,
        );
        expect(find.text('bcrt1qbtcaddress'), findsOneWidget);
        expectSelectedTab(tester, 'Bitcoin');
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'with bitcoinReceiveOff true and neither Lightning nor Liquid offered, open calls onBitcoinReceiveOff instead of opening the flow',
    (tester) async {
      final ctx = await mountApp(tester, initialOff: true, envFails: true);
      await tester.tap(find.text('Open Receive'));
      await tester.pumpAndSettle();

      expect(ctx.offCalls, hasLength(1));
      expect(ctx.router.state.matchedLocation, '/home');
    },
  );
}
