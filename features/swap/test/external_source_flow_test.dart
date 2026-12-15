import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:address_view/address_view.dart';
import 'package:address_view/payment_destination.dart';
import 'package:bull_ark/bull_ark.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:fees/fees.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:receive/receive.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:send/send.dart' show Consolidation;
import 'package:spend/spend.dart';
import 'package:swap_feature/src/domain/usecases/check_swap_spend_admission_usecase.dart';
import 'package:swap_feature/src/domain/usecases/get_swap_exchange_rate_usecase.dart';
import 'package:swap_feature/src/domain/usecases/get_swap_route_usecase.dart';
import 'package:swap_feature/src/domain/usecases/load_internal_ark_transfer_usecase.dart';
import 'package:swap_feature/src/domain/usecases/load_swap_wallets_usecase.dart';
import 'package:swap_feature/src/domain/usecases/load_transfer_network_fees_usecase.dart';
import 'package:swap_feature/src/domain/usecases/load_transfer_preferences_usecase.dart';
import 'package:swap_feature/src/domain/usecases/read_swap_coins_usecase.dart';
import 'package:swap_feature/src/domain/usecases/review_internal_ark_transfer_usecase.dart';
import 'package:swap_feature/src/domain/usecases/verify_transfer_lockup_usecase.dart';
import 'package:swap_feature/src/domain/usecases/watch_transfer_settlement_usecase.dart';
import 'package:swap_feature/src/swap_feature.dart';
import 'package:swap_feature/src/views/swap_confirm_view.dart';
import 'package:swap_feature/src/widgets/swap_from_wallet_dropdown.dart';
import 'package:swap_feature/src/widgets/swap_to_wallet_dropdown.dart';
import 'package:swap_feature/testing.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:sync/sync.dart';
import 'package:transactions/routes.dart';

class _MockLoadPreferences extends Mock
    implements LoadTransferPreferencesUsecase {}

class _MockLoadWallets extends Mock implements LoadSwapWalletsUsecase {}

class _MockLoadFees extends Mock implements LoadTransferNetworkFeesUsecase {}

class _MockVerifyLockup extends Mock implements VerifyTransferLockupUsecase {}

class _MockSpend extends Mock implements Spend {}

class _MockOrders extends Mock implements OrderSwaps {}

class _MockSpendAdmission extends Mock
    implements CheckSwapSpendAdmissionUsecase {}

class _MockDetectString extends Mock implements DetectBitcoinStringUsecase {}

class _MockAddressView extends Mock implements AddressView {}

class _MockReadCoins extends Mock implements ReadSwapCoinsUsecase {}

class _MockExchangeRate extends Mock implements GetSwapExchangeRateUsecase {}

class _MockConsolidation extends Mock implements Consolidation {}

class _MockSwapRoute extends Mock implements GetSwapRouteUsecase {}

class _MockLimitsAndFees extends Mock implements GetSwapLimitsAndFeesUsecase {}

class _MockCreateBtcToLbtc extends Mock
    implements CreateBitcoinToLiquidSwapUsecase {}

class _MockCreateLbtcToBtc extends Mock
    implements CreateLiquidToBitcoinSwapUsecase {}

class _MockRecordLockup extends Mock implements RecordSwapLockupUsecase {}

class _MockRecordPending extends Mock
    implements RecordPendingSwapLockupUsecase {}

class _MockDropPending extends Mock implements DropPendingSwapLockupUsecase {}

class _MockWatchSwap extends Mock implements WatchSwapUsecase {}

class _MockWatchSettlement extends Mock
    implements WatchTransferSettlementUsecase {}

ArkTransferContext _arkContext() {
  final account = ArkAccountId(
    parent: Fingerprint('00112233'),
    network: BitcoinNetwork.mainnet,
    serverIdentity: 'https://ark.invalid',
  );
  return ArkTransferContext(
    config: ArkAccountConfig(
      id: account,
      arkUrl: Uri.parse('https://ark.invalid'),
      primaryEsploraUrl: Uri.parse('https://chain.invalid'),
    ),
    boardSourceWalletId: 'btc-sec',
    snapshot: ArkSnapshot(
      account: account,
      revision: 1,
      observedAt: DateTime.utc(2026),
      stale: false,
      spendable: Sats.fromInt(200000),
    ),
  );
}

class _FakeReceive extends Fake implements Receive {}

class _FakeAssetBundle extends CachingAssetBundle {
  static final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=',
  );
  static final _manifest =
      const StandardMessageCodec().encodeMessage(<Object?, Object?>{}) ??
      ByteData(0);

  @override
  Future<ByteData> load(String key) async =>
      key == 'AssetManifest.bin' ? _manifest : ByteData.sublistView(_png);
}

final class _RecordingSource implements TransferSource {
  @override
  final String id;
  @override
  final String label;
  @override
  final BitcoinNetwork network;

  BigInt? balance;
  String? nextRefundAddress = 'bc1qparefund0000';
  int refundAddressCalls = 0;
  int synchronizeCalls = 0;
  final List<({String address, BigInt amountSat})> payCalls = [];
  Future<String?> Function(
    BuildContext context, {
    required String address,
    required BigInt amountSat,
  })? onPay;

  _RecordingSource({
    this.id = 'post_apocalypse',
    this.label = 'Post-Apocalypse wallet',
    this.network = BitcoinNetwork.mainnet,
    BigInt? balance,
  }) : balance = balance ?? BigInt.from(200000);

  @override
  Future<BigInt?> balanceSat() async => balance;

  @override
  Future<void> synchronize() async {
    synchronizeCalls++;
  }

  @override
  Future<String?> refundAddress() async {
    refundAddressCalls++;
    return nextRefundAddress;
  }

  @override
  Future<String?> pay(
    BuildContext context, {
    required String address,
    required BigInt amountSat,
  }) {
    payCalls.add((address: address, amountSat: amountSat));
    return onPay?.call(context, address: address, amountSat: amountSat) ??
        Future.value(null);
  }
}

final class _PaDestination implements TransferDestination {
  @override
  String get id => 'post_apocalypse';
  @override
  String get label => 'Post-Apocalypse wallet';
  @override
  BitcoinNetwork get network => BitcoinNetwork.mainnet;
  @override
  Future<BigInt?> balanceSat() async => BigInt.from(200000);
  @override
  Future<String?> nextReceiveAddress() async => 'bc1qpadest0000';
  @override
  Future<void> synchronize() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(
      WalletKey(id: 'fallback', network: BitcoinNetwork.mainnet),
    );
    registerFallbackValue(NetworkEnv.mainnet);
    registerFallbackValue(BitcoinNetwork.mainnet);
    registerFallbackValue(LiquidNetwork.mainnet);
    registerFallbackValue(SwapType.bitcoinToLiquid);
    registerFallbackValue(const ToWallet('lq-inst'));
    registerFallbackValue(const FromWallet('btc-sec'));
    registerFallbackValue(const RelativeFee(1));
  });

  late _MockLoadPreferences loadPreferences;
  late _MockLoadWallets loadWallets;
  late _MockLoadFees loadFees;
  late _MockVerifyLockup verifyLockup;
  late _MockSpend spend;
  late _MockOrders orders;
  late _MockSpendAdmission admission;
  late _MockDetectString detectString;
  late _MockAddressView addressView;
  late _MockReadCoins readCoins;
  late _MockExchangeRate exchangeRate;
  late _MockConsolidation consolidation;
  late _MockSwapRoute swapRoute;
  late _MockLimitsAndFees limitsAndFees;
  late _MockCreateBtcToLbtc createBtcToLbtc;
  late _MockCreateLbtcToBtc createLbtcToBtc;
  late _MockRecordLockup recordLockup;
  late _MockRecordPending recordPending;
  late _MockDropPending dropPending;
  late _MockWatchSwap watchSwap;
  late _MockWatchSettlement watchSettlement;
  late ValueNotifier<bool> receivingOff;
  late ValueNotifier<bool> sendingOff;
  late _RecordingSource source;
  late List<String> syncedWalletIds;

  final btcWallet = SwapWallet(
    walletRegistrationForTesting(
      id: 'btc-sec',
      label: 'Secure Bitcoin',
      network: BitcoinNetwork.mainnet,
      isDefault: true,
      signer: WalletSigner.local,
    ),
    BigInt.from(300000),
    false,
  );
  final liquidWallet = SwapWallet(
    walletRegistrationForTesting(
      id: 'lq-inst',
      label: 'Instant Payments',
      network: LiquidNetwork.mainnet,
      isDefault: true,
      signer: WalletSigner.local,
    ),
    BigInt.from(150000),
    false,
  );

  setUp(() {
    loadPreferences = _MockLoadPreferences();
    loadWallets = _MockLoadWallets();
    loadFees = _MockLoadFees();
    verifyLockup = _MockVerifyLockup();
    spend = _MockSpend();
    orders = _MockOrders();
    admission = _MockSpendAdmission();
    detectString = _MockDetectString();
    addressView = _MockAddressView();
    readCoins = _MockReadCoins();
    exchangeRate = _MockExchangeRate();
    consolidation = _MockConsolidation();
    swapRoute = _MockSwapRoute();
    limitsAndFees = _MockLimitsAndFees();
    createBtcToLbtc = _MockCreateBtcToLbtc();
    createLbtcToBtc = _MockCreateLbtcToBtc();
    recordLockup = _MockRecordLockup();
    recordPending = _MockRecordPending();
    dropPending = _MockDropPending();
    watchSwap = _MockWatchSwap();
    watchSettlement = _MockWatchSettlement();
    receivingOff = ValueNotifier<bool>(false);
    sendingOff = ValueNotifier<bool>(false);
    source = _RecordingSource();
    syncedWalletIds = [];
    addTearDown(() {
      receivingOff.dispose();
      sendingOff.dispose();
    });

    when(() => loadPreferences.execute()).thenAnswer(
      (_) async => const Ok((
        bitcoinUnit: BitcoinUnit.sats,
        currencyCode: 'CAD',
        activeNetwork: NetworkEnv.mainnet,
      )),
    );
    when(
      () => loadWallets.execute(NetworkEnv.mainnet),
    ).thenAnswer((_) async => Ok([btcWallet, liquidWallet]));
    when(() => loadFees.execute(NetworkEnv.mainnet)).thenAnswer(
      (_) async => Ok((
        bitcoin: FeeOptions(
          fastest: const RelativeFee(5),
          economic: const RelativeFee(3),
          slow: const RelativeFee(2),
          minRelay: const RelativeFee(1),
        ),
        liquid: FeeOptions(
          fastest: const RelativeFee(1),
          economic: const RelativeFee(1),
          slow: const RelativeFee(1),
          minRelay: const RelativeFee(1),
        ),
      )),
    );
    when(
      () => exchangeRate.execute(currencyCode: any(named: 'currencyCode')),
    ).thenAnswer((_) async => const Ok(100000.0));
    when(
      () => orders.getPendingOrders(),
    ).thenAnswer((_) async => const Ok(<OrderSwapRecord>[]));
    when(
      () => swapRoute.execute(),
    ).thenAnswer((_) async => SwapRoute.boltzWithExchangeFallback);
    when(() => consolidation.isRequired(any())).thenAnswer(
      (_) async => const Ok(false),
    );
    when(() => limitsAndFees.execute(SwapType.bitcoinToLiquid)).thenAnswer(
      (_) async => const Ok((
        SwapLimits(min: 1000, max: 1000000),
        SwapFees(
          boltzFee: 500,
          lockupFee: 400,
          claimFee: 100,
          serverNetworkFees: 200,
        ),
      )),
    );
    when(() => limitsAndFees.execute(SwapType.liquidToBitcoin)).thenAnswer(
      (_) async => const Ok((
        SwapLimits(min: 1000, max: 1000000),
        SwapFees(
          boltzFee: 500,
          lockupFee: 100,
          claimFee: 400,
          serverNetworkFees: 200,
        ),
      )),
    );
    when(() => watchSwap.execute(any())).thenAnswer((_) => const Stream.empty());
    when(
      () => addressView.receiveAddress(walletId: 'lq-inst'),
    ).thenAnswer(
      (_) async => Ok(
        WalletAddress(
          walletId: 'lq-inst',
          index: 0,
          address: 'lq1startup0000',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      ),
    );
    when(
      () => spend.prepareLiquid(
        walletId: any(named: 'walletId'),
        address: any(named: 'address'),
        amountSat: any(named: 'amountSat'),
        feeRate: any(named: 'feeRate'),
        drain: any(named: 'drain'),
      ),
    ).thenAnswer(
      (_) async => const Err(SpendInsufficientFundsFailure()),
    );
  });

  TransferBloc createBloc({bool includeDestination = true}) => TransferBloc(
    loadPreferencesUsecase: loadPreferences,
    getWalletsUsecase: loadWallets,
    loadNetworkFeesUsecase: loadFees,
    synchronizeWallet: (key) async {
      syncedWalletIds.add(key.id);
      return const Ok(null);
    },
    verifyChainSwapAmountSendUsecase: verifyLockup,
    spend: spend,
    orders: orders,
    checkSwapSpendAdmissionUsecase: admission,
    detectBitcoinStringUsecase: detectString,
    getReceiveAddressUsecase: addressView,
    getCoinsUsecase: readCoins,
    getSwapExchangeRateUsecase: exchangeRate,
    consolidation: consolidation,
    getSwapRouteUsecase: swapRoute,
    getSwapLimitsAndFeesUsecase: limitsAndFees,
    createBitcoinToLiquidSwapUsecase: createBtcToLbtc,
    createLiquidToBitcoinSwapUsecase: createLbtcToBtc,
    recordSwapLockupUsecase: recordLockup,
    recordPendingSwapLockupUsecase: recordPending,
    dropPendingSwapLockupUsecase: dropPending,
    watchSwapUsecase: watchSwap,
    watchSettlement: watchSettlement,
    destinations: includeDestination ? () => [_PaDestination()] : null,
    sources: () => [source],
    receivingOff: receivingOff,
    sendingOff: sendingOff,
  );

  Future<
    ({
      List<({String route, String? id, String? walletId})> openedDetails,
      GoRouter router,
    })
  >
  mountSwap(WidgetTester t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final openedDetails = <({String route, String? id, String? walletId})>[];
    final arkLoad = LoadInternalArkTransferUsecase(() => null);
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (ctx, _) => TextButton(
            onPressed: () => SwapNavigation.open(ctx),
            child: const Text('OpenSwap'),
          ),
        ),
        SwapRouter.route(
          createTransfer: createBloc,
          createArk: () => InternalArkTransferCubit(
            arkLoad,
            ReviewInternalArkTransferUsecase(arkLoad, _FakeReceive()),
          ),
        ),
        GoRoute(
          name: TransactionsRoute.transactionDetails.name,
          path: '/transaction/:txId',
          builder: (_, state) {
            openedDetails.add((
              route: 'tx',
              id: state.pathParameters['txId'],
              walletId: state.uri.queryParameters['walletId'],
            ));
            return Scaffold(
              body: Text('Details:${state.uri.queryParameters['walletId']}'),
            );
          },
        ),
        GoRoute(
          name: TransactionsRoute.swapTransactionDetails.name,
          path: '/transaction/swap/:swapId',
          builder: (_, state) {
            openedDetails.add((
              route: 'swap',
              id: state.pathParameters['swapId'],
              walletId: state.uri.queryParameters['walletId'],
            ));
            return Scaffold(
              body: Text(
                'SwapDetails:${state.uri.queryParameters['walletId']}',
              ),
            );
          },
        ),
      ],
    );
    addTearDown(router.dispose);

    await t.pumpWidget(
      DefaultAssetBundle(
        bundle: _FakeAssetBundle(),
        child: MaterialApp.router(
          theme: AppTheme.themeData(AppThemeType.light),
          locale: const Locale('en'),
          localizationsDelegates: BullUiLocalizations.localizationsDelegates,
          routerConfig: router,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('OpenSwap'));
    await t.pumpAndSettle();
    return (openedDetails: openedDetails, router: router);
  }

  testWidgets(
    'source and destination lists follow normal, preparation, post-apocalypse, and no self-swap rules',
    (t) async {
      await mountSwap(t);

      List<SwapWallet> dropdownItems(Type dropdownType) {
        final dd = t.widget<BullDropdown<SwapWallet>>(
          find.descendant(
            of: find.byType(dropdownType),
            matching: find.byType(BullDropdown<SwapWallet>),
          ),
        );
        return dd.items.map((e) => e.value).toList();
      }

      // Normal mode: external source listed beside app wallets; Bitcoin app
      // wallet allowed as destination; PA never offered as destination for PA.
      var fromIds = dropdownItems(SwapFromWalletDropdown).map((w) => w.id).toSet();
      expect(fromIds, {'btc-sec', 'lq-inst', 'post_apocalypse'});

      await t.tap(
        find.descendant(
          of: find.byType(SwapFromWalletDropdown),
          matching: find.byType(BullDropdown<SwapWallet>),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Post-Apocalypse wallet').last);
      await t.pumpAndSettle();

      final toItemsNormalPa = dropdownItems(SwapToWalletDropdown);
      expect(toItemsNormalPa.map((w) => w.id).toSet(), {'btc-sec', 'lq-inst'});
      expect(toItemsNormalPa.any((w) => w.isDestination), isFalse);

      // Preparation mode: still lists app wallets + external source, but
      // offers NO Bitcoin inventory wallet as destination for ANY source.
      receivingOff.value = true;
      await t.pumpAndSettle();

      fromIds = dropdownItems(SwapFromWalletDropdown).map((w) => w.id).toSet();
      expect(fromIds, {'btc-sec', 'lq-inst', 'post_apocalypse'});
      expect(
        dropdownItems(SwapToWalletDropdown).map((w) => w.id).toSet(),
        {'lq-inst'},
      );

      await t.tap(
        find.descendant(
          of: find.byType(SwapFromWalletDropdown),
          matching: find.byType(BullDropdown<SwapWallet>),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Instant payments').last);
      await t.pumpAndSettle();
      expect(
        dropdownItems(SwapToWalletDropdown)
            .where((w) => w.isBitcoin && !w.isDestination),
        isEmpty,
      );

      await t.tap(
        find.descendant(
          of: find.byType(SwapFromWalletDropdown),
          matching: find.byType(BullDropdown<SwapWallet>),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Secure Bitcoin').last);
      await t.pumpAndSettle();
      expect(
        dropdownItems(SwapToWalletDropdown).map((w) => w.id).toSet(),
        {'lq-inst', 'post_apocalypse'},
      );

      // Post-Apocalypse mode: ONLY external sources listed in From;
      // NO Bitcoin inventory wallet offered as destination.
      sendingOff.value = true;
      await t.pumpAndSettle();
      fromIds = dropdownItems(SwapFromWalletDropdown).map((w) => w.id).toSet();
      expect(fromIds, {'post_apocalypse'});
      expect(
        dropdownItems(SwapToWalletDropdown).map((w) => w.id).toSet(),
        {'lq-inst'},
      );
    },
  );

  testWidgets(
    'TransferSource + Instant Payments uses Boltz (not Exchange or spend), checks refundAddress, omits source fee line, and confirms via pay',
    (t) async {
      sendingOff.value = true;
      receivingOff.value = true;
      source.nextRefundAddress = null;

      final swap = Swap.chain(
        id: 'swap-pa-0001',
        keyIndex: 1,
        type: SwapType.bitcoinToLiquid,
        status: SwapStatus.pending,
        network: BitcoinNetwork.mainnet,
        creationTime: DateTime.utc(2026, 7),
        sendWalletId: 'post_apocalypse',
        receiveWalletId: 'lq-inst',
        paymentAddress: 'bc1qlockup0001',
        paymentAmount: 100000,
        refundAddress: 'bc1qparefund0000',
        expectedOnchainAmount: 98500,
        fees: const SwapFees(
          boltzFee: 500,
          lockupFee: 400,
          claimFee: 100,
          serverNetworkFees: 200,
        ),
      );

      when(
        () => createBtcToLbtc.execute(
          sendWalletId: any(named: 'sendWalletId'),
          amountSat: any(named: 'amountSat'),
          destination: any(named: 'destination'),
          payer: any(named: 'payer'),
        ),
      ).thenAnswer((_) async => Ok(swap as ChainSwap));
      when(
        () => recordLockup.execute(
          swapId: any(named: 'swapId'),
          txid: any(named: 'txid'),
          lockupFeeSat: any(named: 'lockupFeeSat'),
        ),
      ).thenAnswer((_) async => Ok(swap));

      final harness = await mountSwap(t);

      await t.enterText(find.byType(TextField).first, '100000');
      await t.pumpAndSettle();

      // When refundAddress() returns null, no swap is created.
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();
      expect(source.refundAddressCalls, 1);
      verifyNever(
        () => createBtcToLbtc.execute(
          sendWalletId: any(named: 'sendWalletId'),
          amountSat: any(named: 'amountSat'),
          destination: any(named: 'destination'),
          payer: any(named: 'payer'),
        ),
      );
      expect(find.byType(SwapConfirmView), findsNothing);

      // Provide refundAddress -> Boltz chain swap created & Confirm shown.
      clearInteractions(orders);
      clearInteractions(swapRoute);
      source.nextRefundAddress = 'bc1qparefund0000';
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();

      verify(
        () => createBtcToLbtc.execute(
          sendWalletId: 'post_apocalypse',
          amountSat: 100800,
          destination: any(
            named: 'destination',
            that: isA<ToWallet>().having((d) => d.walletId, 'walletId', 'lq-inst'),
          ),
          payer: const FromExternal(
            'post_apocalypse',
            refundAddress: 'bc1qparefund0000',
          ),
        ),
      ).called(1);
      verifyZeroInteractions(orders);
      verifyNever(() => swapRoute.execute());
      verifyZeroInteractions(spend);
      expect(find.byType(SwapConfirmView), findsOneWidget);
      expect(find.byType(BullOnchainSendInfoSection), findsNothing);
      expect(find.text('Send network fee'), findsNothing);

      // Confirm awaits pay(); null keeps Confirm and records nothing.
      final cancelCompleter = Completer<String?>();
      source.onPay = (_, {required address, required amountSat}) =>
          cancelCompleter.future;
      await t.tap(find.widgetWithText(BullButton, 'Confirm'));
      await t.pump();
      expect(source.payCalls, [
        (address: 'bc1qlockup0001', amountSat: BigInt.from(100000)),
      ]);
      expect(harness.openedDetails, isEmpty);
      cancelCompleter.complete(null);
      await t.pumpAndSettle();
      expect(find.byType(SwapConfirmView), findsOneWidget);
      expect(harness.openedDetails, isEmpty);
      verifyNever(
        () => recordLockup.execute(
          swapId: any(named: 'swapId'),
          txid: any(named: 'txid'),
          lockupFeeSat: any(named: 'lockupFeeSat'),
        ),
      );

      // Confirm again and return txid -> records lockup and navigates with Liquid walletId.
      source.onPay = (_, {required address, required amountSat}) async =>
          'pa-lockup-txid';
      await t.tap(find.widgetWithText(BullButton, 'Confirm'));
      await t.pumpAndSettle();

      verify(
        () => recordLockup.execute(
          swapId: 'swap-pa-0001',
          txid: 'pa-lockup-txid',
          lockupFeeSat: null,
        ),
      ).called(1);
      expect(syncedWalletIds, contains('lq-inst'));
      expect(harness.openedDetails, [
        (route: 'swap', id: 'swap-pa-0001', walletId: 'lq-inst'),
      ]);
      verifyZeroInteractions(spend);
    },
  );

  testWidgets(
    'TransferSource + Secure Bitcoin same-chain resolves address without spend, omits source fee UI, and calls pay',
    (t) async {
      when(
        () => addressView.receiveAddress(walletId: 'btc-sec'),
      ).thenAnswer(
        (_) async => Ok(
          WalletAddress(
            walletId: 'btc-sec',
            index: 0,
            address: 'bc1qsecure0001',
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
        ),
      );
      final harness = await mountSwap(t);

      await t.tap(find.byType(SwapFromWalletDropdown));
      await t.pumpAndSettle();
      await t.tap(find.text('Post-Apocalypse wallet').last);
      await t.pumpAndSettle();

      await t.tap(find.byType(SwapToWalletDropdown));
      await t.pumpAndSettle();
      await t.tap(find.text('Secure Bitcoin').last);
      await t.pumpAndSettle();
      clearInteractions(spend);

      await t.enterText(find.byType(TextField).first, '55000');
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(BullButton, 'Continue'));
      await t.pumpAndSettle();

      verifyZeroInteractions(spend);
      expect(find.byType(SwapConfirmView), findsOneWidget);
      expect(find.byType(BullOnchainSendInfoSection), findsNothing);

      // Cancel keeps Confirm, non-null txid opens Details on Secure Bitcoin.
      source.onPay = (_, {required address, required amountSat}) async => null;
      await t.tap(find.widgetWithText(BullButton, 'Confirm'));
      await t.pumpAndSettle();
      expect(find.byType(SwapConfirmView), findsOneWidget);
      expect(harness.openedDetails, isEmpty);

      source.onPay = (_, {required address, required amountSat}) async =>
          'pa-btc-same-txid';
      await t.tap(find.widgetWithText(BullButton, 'Confirm'));
      await t.pumpAndSettle();

      expect(source.payCalls, [
        (address: 'bc1qsecure0001', amountSat: BigInt.from(55000)),
        (address: 'bc1qsecure0001', amountSat: BigInt.from(55000)),
      ]);
      expect(harness.openedDetails, [
        (route: 'tx', id: 'pa-btc-same-txid', walletId: 'btc-sec'),
      ]);
      verifyZeroInteractions(spend);
    },
  );

  test('InternalTransfer enforces no self-swap and canReceive/isSource rules', () {
    final ark = _arkContext();
    const btc = TransferWallet(
      id: 'btc-sec',
      label: 'Secure Bitcoin',
      kind: TransferWalletKind.bitcoin,
      network: BitcoinNetwork.mainnet,
      balance: null,
      canSend: true,
      canReceive: false,
    );
    const lq = TransferWallet(
      id: 'lq-inst',
      label: 'Instant payments',
      kind: TransferWalletKind.liquid,
      network: BitcoinNetwork.mainnet,
      balance: null,
      canSend: false,
    );
    final paSource = TransferWallet(
      id: 'post_apocalypse',
      label: 'Post-Apocalypse wallet',
      kind: TransferWalletKind.bitcoin,
      network: BitcoinNetwork.mainnet,
      balance: BigInt.from(200000),
      canSend: true,
      isSource: true,
    );
    const paDest = TransferWallet(
      id: 'post_apocalypse',
      label: 'Post-Apocalypse wallet',
      kind: TransferWalletKind.bitcoin,
      network: BitcoinNetwork.mainnet,
      balance: null,
      canSend: false,
      isDestination: true,
    );
    expect(
      InternalTransfer(from: paSource, to: lq, ark: ark, rawAmount: '1000').failure,
      isNull,
    );
    expect(
      InternalTransfer(from: paSource, to: btc, ark: ark, rawAmount: '1000').failure,
      isA<SwapUnsupportedNetworkFailure>(),
    );
    expect(
      InternalTransfer(from: lq, to: paDest, ark: ark, rawAmount: '1000').failure,
      isA<SwapUnsupportedNetworkFailure>(),
    );
    expect(
      InternalTransfer(from: paSource, to: paDest, ark: ark, rawAmount: '1000').failure,
      isA<SwapUnsupportedNetworkFailure>(),
    );
    expect(
      InternalTransfer(from: btc, to: paSource, ark: ark, rawAmount: '1000').failure,
      isA<SwapUnsupportedNetworkFailure>(),
    );
  });
}
