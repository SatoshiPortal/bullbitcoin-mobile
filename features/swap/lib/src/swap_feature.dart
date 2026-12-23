import 'package:send/send.dart';

import 'domain/usecases/refresh_pending_order_swaps_usecase.dart';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:address_view/address_view.dart';
import 'package:address_view/payment_destination.dart';
import 'package:bull_ark/bull_ark.dart' show ArkTransferFacade;
import 'package:bull_pricer/bull_pricer.dart';
import 'package:fees/fees.dart';
import 'package:labels/labels.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:receive/receive.dart';
import 'package:secrets/secrets.dart';
import 'package:signers/storage.dart';
import 'package:spend/spend.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:sync/sync.dart' show Sync, SyncFailure, WalletKey;
import 'package:transactions/transactions.dart' show Transactions;

import 'autoswap/autoswap_watcher.dart';
import 'autoswap/data/boltz_autoswap_provider.dart';
import 'autoswap/data/exchange_autoswap_provider.dart';
import 'autoswap/domain/usecases/load_autoswap_settings_usecase.dart';
import 'autoswap/domain/usecases/save_autoswap_settings_usecase.dart';
import 'autoswap/presentation/autoswap_settings_cubit.dart';
import 'autoswap/autoswap_settings_view.dart';
import 'domain/swap_sync_port.dart';
import 'domain/usecases/apply_completed_order_swap_labels_usecase.dart';
import 'domain/usecases/check_swap_spend_admission_usecase.dart';
import 'domain/usecases/create_receive_order_swap_usecase.dart';
import 'domain/usecases/get_swap_amount_quotes_usecase.dart';
import 'domain/usecases/get_swap_exchange_rate_usecase.dart';
import 'domain/usecases/get_swap_route_usecase.dart';
import 'domain/usecases/load_internal_ark_transfer_usecase.dart';
import 'domain/usecases/load_swap_wallets_usecase.dart';
import 'domain/usecases/load_transfer_network_fees_usecase.dart';
import 'domain/usecases/load_transfer_preferences_usecase.dart';
import 'domain/usecases/read_transfer_payment_animations_usecase.dart';
import 'domain/usecases/read_swap_coins_usecase.dart';
import 'domain/usecases/refresh_order_swaps_usecase.dart';
import 'domain/usecases/review_internal_ark_transfer_usecase.dart';
import 'domain/usecases/schedule_order_swap_refresh_usecase.dart';
import 'domain/usecases/verify_transfer_lockup_usecase.dart';
import 'domain/usecases/watch_transfer_settlement_usecase.dart';
import 'order_swap_watcher.dart';
import 'presentation/internal_ark_transfer_cubit.dart';
import 'presentation/transfer_bloc.dart';
import 'swap_router.dart';

import 'domain/usecases/get_swap_route_settings_usecase.dart';
import 'domain/usecases/check_swap_server_usecase.dart';
import 'domain/usecases/get_swap_server_usecase.dart';
import 'domain/usecases/set_swap_exchange_fallback_usecase.dart';
import 'domain/usecases/set_swap_route_override_usecase.dart';
import 'domain/usecases/set_swap_server_usecase.dart';
import 'domain/usecases/get_zero_conf_policy_usecase.dart';
import 'domain/usecases/set_zero_conf_policy_usecase.dart';
import 'presentation/swap_settings_cubit.dart';
import 'presentation/swap_restore_cubit.dart';
import 'presentation/swap_rescue_cubit.dart';
import 'domain/usecases/get_swap_rescue_wallets_usecase.dart';
import 'views/swap_restore_view.dart';
import 'views/swap_rescue_details_view.dart';
import 'swap_l10n.dart';
import 'swap_watchers.dart';
import 'views/swap_settings_view.dart';

const _settingsRoute = 'swapSettings';

const _autoswapRoute = 'autoswapSettings';
const _autoswapPath = 'autoswap-settings';
const _restoreRoute = 'swapRestore';
const _rescueRoute = 'swapRescue';

/// The two swap refresh entry points used by foreground wallet sync.
abstract interface class SwapActivity {
  Future<void> retryOngoingSwaps();
  Future<Result<OrderSwapRefreshBatch, SwapFailure>> refreshOrdersWithOutcome();
}

abstract interface class SwapFeature implements SwapActivity {
  List<GoRoute> get routes;
  GoRoute get autoswapSettingsRoute;
  List<GoRoute> get recoveryRoutes;
  bool get isWatchingOrders;
  bool get isWatchingAutoswap;
  Future<Result<OrderSwapRecord, ReceiveFailure>> createReceiveOrder({
    required ReceiveWallet wallet,
    required int amountSat,
    String? note,
  });
  void start({required bool watchOrders, required bool watchAutoswap});
  Future<void> dispose();

  /// Revokes the order and autoswap watchers now. Completes once each is
  /// confirmed stopped, an autoswap in progress included.
  Future<void> suspend();

  /// Restarts what [suspend] stopped, once, after it completed.
  void resume();

  factory SwapFeature.mount({
    required Swaps swaps,
    required OrderSwaps orders,
    required WalletInventory inventory,
    required Sync sync,
    required Future<Result<void, SyncFailure>> Function(WalletKey) synchronize,
    required Stream<WalletKey> finished,
    required SignerDevices Function() signerDevices,
    required Preferences preferences,
    required Fees fees,
    required Spend spend,
    required AddressView addresses,
    required Receive receive,
    required Labels labels,
    required Transactions transactions,
    required SwapSyncPort Function() scheduler,
    required ArkTransferFacade? Function() ark,
  }) {
    final wallets = LoadSwapWalletsUsecase(inventory, sync, signerDevices);
    final limits = GetSwapLimitsAndFeesUsecase(swaps.boltz);
    final liquidToBitcoin = CreateLiquidToBitcoinSwapUsecase(
      swaps.boltz,
      swaps.watcher,
    );
    final bitcoinToLiquid = CreateBitcoinToLiquidSwapUsecase(
      swaps.boltz,
      swaps.watcher,
    );
    final recordLockup = RecordSwapLockupUsecase(swaps.resolver, swaps.watcher);
    final recordPending = RecordPendingSwapLockupUsecase(swaps.resolver);
    final dropPending = DropPendingSwapLockupUsecase(swaps.resolver);
    final boltzAutoswap = BoltzAutoswapProvider(
      limits,
      liquidToBitcoin,
      recordLockup,
      recordPending,
      dropPending,
      wallets,
      spend,
      addresses,
      labels,
    );
    final exchangeAutoswap = ExchangeAutoswapProvider(
      wallets,
      spend,
      addresses,
      orders,
      labels,
    );
    final autoswap = Autoswap.open(
      readSettings: (network) async =>
          (await swaps.readAutoSwap(network: network)).mapErr(
            (failure) => switch (failure) {
              SwapsUnsupportedNetworkFailure() =>
                const AutoswapUnsupportedNetworkFailure(),
              _ => AutoswapSettingsUnavailableFailure(
                failure.runtimeType.toString(),
              ),
            },
          ),
      resolveRoute: swaps.resolveRoute,
      runBoltz: boltzAutoswap.execute,
      runExchange: exchangeAutoswap.execute,
    );
    final loadArk = LoadInternalArkTransferUsecase(ark);
    AutoSwapSettingsCubit createAutoSwapSettings() => AutoSwapSettingsCubit(
      loadAutoswapSettingsUsecase: LoadAutoswapSettingsUsecase(
        autoSwapSettings: swaps,
        getSettingsUsecase: preferences,
        walletRepository: wallets,
      ),
      saveAutoswapSettingsUsecase: SaveAutoswapSettingsUsecase(swaps),
      environmentTransitions: preferences.environmentTransitions,
      environmentChanging: preferences.isEnvironmentChanging,
    )..loadSettings();

    final routes = [
      SwapRouter.route(
        createTransfer: () => TransferBloc(
          getSwapAmountQuotesUsecase: GetSwapAmountQuotesUsecase(
            settings: preferences,
            read: Pricer.getIndexPrices,
          ),
          loadPreferencesUsecase: LoadTransferPreferencesUsecase(preferences),
          getWalletsUsecase: wallets,
          loadNetworkFeesUsecase: LoadTransferNetworkFeesUsecase(fees: fees),
          synchronizeWallet: synchronize,
          verifyChainSwapAmountSendUsecase: VerifyTransferLockupUsecase(sync),
          spend: spend,
          consolidation: Consolidation.open(spend),
          orders: orders,
          checkSwapSpendAdmissionUsecase: CheckSwapSpendAdmissionUsecase(sync),
          detectBitcoinStringUsecase: DetectBitcoinStringUsecase(),
          getReceiveAddressUsecase: addresses,
          getCoinsUsecase: ReadSwapCoinsUsecase(sync),
          getSwapExchangeRateUsecase: GetSwapExchangeRateUsecase(
            getSettingsUsecase: preferences,
            getIndexPrice: Pricer.getIndexPrice,
          ),
          getSwapRouteUsecase: GetSwapRouteUsecase(swaps),
          getSwapLimitsAndFeesUsecase: limits,
          createBitcoinToLiquidSwapUsecase: bitcoinToLiquid,
          createLiquidToBitcoinSwapUsecase: liquidToBitcoin,
          recordSwapLockupUsecase: recordLockup,
          recordPendingSwapLockupUsecase: recordPending,
          dropPendingSwapLockupUsecase: dropPending,
          watchSwapUsecase: WatchSwapUsecase(swaps.store),
          watchSettlement: WatchTransferSettlementUsecase(transactions),
          readPaymentAnimationsUsecase: ReadTransferPaymentAnimationsUsecase(
            preferences,
          ),
        ),
        createArk: () => InternalArkTransferCubit(
          loadArk,
          ReviewInternalArkTransferUsecase(loadArk, receive),
        ),
      ),
      swapSettingsRoute(
        swaps,
        swaps,
        swaps.boltz,
        zeroConf: swaps,
        createAutoSwapSettings: createAutoSwapSettings,
      ),
    ];
    return _SwapFeature(
      List.unmodifiable(routes),
      swapRecoveryRoutes(
        createRestore: () => SwapRestoreCubit(
          restoreSwapsUsecase: RestoreSwapsUsecase(swaps.resolver, swaps.store),
        )..restore(),
        createRescue: (restorable) => SwapRescueCubit(
          rescueSwapUsecase: RescueSwapUsecase(
            swaps.resolver,
            swaps.store,
            swaps.watcher,
          ),
          getRescueWalletsUsecase: GetSwapRescueWalletsUsecase(
            inventory: inventory,
            environment: preferences,
          ),
          getLockupAmountsUsecase: GetRescueLockupAmountsUsecase(
            swaps.resolver,
          ),
          restored: restorable.swap,
        ),
      ),
      GoRoute(
        name: _autoswapRoute,
        path: _autoswapPath,
        builder: (_, _) => BlocProvider(
          create: (_) => createAutoSwapSettings(),
          child: const AutoSwapSettingsView(),
        ),
      ),
      RefreshOrderSwapsUsecase(
        RefreshPendingOrderSwapsUsecase(orders),
        ApplyCompletedOrderSwapLabelsUsecase(orders, transactions, labels),
      ),
      RetryOngoingSwapsUsecase(swaps.watcher),
      CreateReceiveOrderSwapUsecase(orders, addresses),
      OrderSwapWatcher(
        ScheduleOrderSwapRefreshUsecase(scheduler),
        isAppUpdateRequired: () => orders.isAppUpdateRequired,
      ),
      AutoswapWatcher(
        finished
            .asyncMap((key) async {
              final wallet = await inventory.readWallet(key.id);
              return switch (wallet) {
                Ok(:final value) when value.network == key.network => key,
                _ => null,
              };
            })
            .where((key) => key != null)
            .cast<WalletKey>(),
        autoswap,
      ),
    );
  }
}

List<GoRoute> swapRecoveryRoutes({
  required SwapRestoreCubit Function() createRestore,
  required SwapRescueCubit Function(RestorableSwap) createRescue,
}) => [
  GoRoute(
    name: _restoreRoute,
    path: 'swap-restore',
    builder: (_, _) => BlocProvider(
      create: (_) => createRestore(),
      child: const SwapRestoreView(),
    ),
  ),
  GoRoute(
    name: _rescueRoute,
    path: 'swap-rescue',
    redirect: (_, state) => state.extra is RestorableSwap
        ? null
        : state.namedLocation(_restoreRoute),
    builder: (_, state) => switch (state.extra) {
      final RestorableSwap restorable => BlocProvider(
        create: (_) => createRescue(restorable),
        child: SwapRescueDetailsView(restorable: restorable),
      ),
      _ => const SizedBox.shrink(),
    },
  ),
];

final class _SwapFeature implements SwapFeature {
  @override
  final List<GoRoute> routes;
  @override
  final List<GoRoute> recoveryRoutes;
  @override
  final GoRoute autoswapSettingsRoute;
  final RefreshOrderSwapsUsecase _refresh;
  final RetryOngoingSwapsUsecase _retry;
  final CreateReceiveOrderSwapUsecase _createReceiveOrder;
  final SwapWatchers _watchers;

  _SwapFeature(
    this.routes,
    this.recoveryRoutes,
    this.autoswapSettingsRoute,
    this._refresh,
    this._retry,
    this._createReceiveOrder,
    OrderSwapWatcher ordersWatcher,
    AutoswapWatcher autoswapWatcher,
  ) : _watchers = SwapWatchers(ordersWatcher, autoswapWatcher);

  @override
  bool get isWatchingOrders => _watchers.isWatchingOrders;
  @override
  bool get isWatchingAutoswap => _watchers.isWatchingAutoswap;

  @override
  Future<Result<OrderSwapRecord, ReceiveFailure>> createReceiveOrder({
    required ReceiveWallet wallet,
    required int amountSat,
    String? note,
  }) => _createReceiveOrder.execute(
    wallet: wallet,
    amountSat: amountSat,
    note: note,
  );

  @override
  void start({required bool watchOrders, required bool watchAutoswap}) =>
      _watchers.start(watchOrders: watchOrders, watchAutoswap: watchAutoswap);

  @override
  Future<void> dispose() => _watchers.dispose();

  @override
  Future<void> suspend() => _watchers.suspend();

  @override
  void resume() => _watchers.resume();

  @override
  Future<void> retryOngoingSwaps() => _retry.execute();

  @override
  Future<Result<OrderSwapRefreshBatch, SwapFailure>>
  refreshOrdersWithOutcome() => _refresh.execute();
}

abstract final class SwapNavigation {
  static Future<void> openRestore(BuildContext context) =>
      context.pushNamed<void>(_restoreRoute);

  static Future<void> openRescue(BuildContext context, RestorableSwap swap) =>
      context.pushNamed<void>(_rescueRoute, extra: swap);

  static Future<void> open(BuildContext context) =>
      context.pushNamed<void>(TransferRoute.swap.name);

  static Future<void> openAutoSwapEditor(BuildContext context) =>
      context.pushNamed<void>(_autoswapRoute);

  static String settingsTitle(String localeName) =>
      swapCopy(localeName).swapSettingsTitle;

  static Iterable<String> settingsSearchTerms(
    String localeName, {
    required bool includeAutoSwap,
    required bool includeProviderOverride,
  }) {
    final copy = swapCopy(localeName);
    return [
      copy.swapSettingsTitle,
      copy.swapSettingsExchangeFallbackLabel,
      copy.swapServerTitle,
      copy.swapSettingsRecover,
      if (includeProviderOverride) copy.swapSettingsProviderOverride,
      if (includeAutoSwap) ...[
        copy.swapSettingsAutoSwap,
        copy.autoswapSettingsTitle,
      ],
    ];
  }

  static Future<void> openSettings(BuildContext context) =>
      context.pushNamed<void>(_settingsRoute);
}

GoRoute swapSettingsRoute(
  SwapRouting routing,
  SwapServerSettings servers,
  BoltzSwaps boltz, {
  required ZeroConfPolicySettings zeroConf,
  required AutoSwapSettingsCubit Function() createAutoSwapSettings,
}) => GoRoute(
  name: _settingsRoute,
  path: '/swap-settings',
  builder: (_, _) => MultiBlocProvider(
    providers: [
      BlocProvider(create: (_) => createAutoSwapSettings()),
      BlocProvider(
        create: (_) => SwapSettingsCubit(
          getSwapRouteSettingsUsecase: GetSwapRouteSettingsUsecase(routing),
          setSwapExchangeFallbackUsecase: SetSwapExchangeFallbackUsecase(
            routing,
          ),
          setSwapRouteOverrideUsecase: SetSwapRouteOverrideUsecase(routing),
          getSwapServerUsecase: GetSwapServerUsecase(servers),
          setSwapServerUsecase: SetSwapServerUsecase(servers),
          checkSwapServerUsecase: CheckSwapServerUsecase(boltz),
          getZeroConfPolicyUsecase: GetZeroConfPolicyUsecase(zeroConf),
          setZeroConfPolicyUsecase: SetZeroConfPolicyUsecase(zeroConf),
        )..load(),
      ),
    ],
    child: const SwapSettingsView(),
  ),
);
