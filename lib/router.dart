import 'dart:async';

import 'package:address_view/address_view.dart' show AddressView;
import 'package:address_view/routes.dart';
import 'package:all_seed_view/setup.dart' show AllSeedViewFeature;
import 'package:bull_ark/bull_ark.dart' show ArkAccountsFacade;
import 'package:receive/receive.dart' show Receive;
import 'package:secrets/custody.dart' show SeedReferences;
import 'package:signers/storage.dart' show SignerDevices;
import 'package:silent/silent.dart' show Silent;
import 'package:swaps/swaps.dart' show SwapStore, Swaps;
import 'package:sync/setup.dart'
    show ElectrumSync, ForegroundWalletSynchronization, WalletCatalogPort;
import 'package:sync/sync.dart' show Sync, WalletKey;
import 'package:transactions/transactions.dart' show Transactions;
import 'package:secrets/storage.dart';
import 'package:secrets/secrets.dart';
import 'package:backup_metadata/setup.dart' show BackupMetadataFeature;
import 'package:backups/backups.dart';
import 'package:bull_recoverbull/storage.dart';
import 'package:bb_mobile/generated/flutter_gen/assets.gen.dart';
import 'package:exchange/exchange.dart';
import 'package:bull_ark/ark_ui_setup.dart';
import 'package:bull_exchange/bull_exchange.dart'
    show
        BullExchangeFeature,
        BullExchangeNavigation,
        BuyRoute,
        ExchangeFailureL10n,
        ExchangeGuardedPaths,
        ExchangeSettingsHost,
        ExchangeSessionScope,
        ExchangeRouteGuard,
        PayRoute,
        SellRoute;
import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullBrandAssets, BullShareIdentifier, BullSnackBar;
import 'package:settings/settings.dart';
import 'package:shortcuts/shortcuts.dart';
import 'package:shortcuts/setup.dart';
import 'package:bull_logs/bull_logs.dart';
import 'package:btc_map/btc_map.dart';
import 'package:provisioning/provisioning.dart' show NetworkWalletProvisioning;

import 'package:bb_mobile/localization/app_localizations_context.dart';
import 'package:startup/startup.dart' show RouteErrorView;
import 'package:announcements/setup.dart';
import 'package:views/setup.dart' show ViewsFeature;
import 'package:swaps/order_swaps.dart' show OrderSwaps;
import 'package:access/setup.dart';
import 'package:label_editor/setup.dart';
import 'package:labels/labels.dart';
import 'package:bip85/bip85.dart';
import 'package:signers/routes.dart';
import 'package:send/send.dart';
import 'package:send/setup.dart';
import 'package:electrum/electrum.dart' show Electrum;
import 'package:fees/fees.dart' show Fees;
import 'package:spend/spend.dart' show Spend;
import 'package:coins/coins.dart';
import 'package:coins/setup.dart';
import 'package:network/network.dart';
import 'package:fees_feature/fees_feature.dart' show FeesFeature;
import 'package:swap_feature/swap_feature.dart'
    show OrderSwapUnderReviewCard, SwapFeature, SwapNavigation;
import 'package:wallet_import/setup.dart';
import 'package:onboarding/setup.dart';
import 'package:receive/setup.dart' show ReceiveFeature;
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_ui/pages.dart'
    show SilentWalletBalance, WalletHomeAppBar, WalletHomeScaffold;
import 'package:overview/overview.dart'
    show
        OverviewHomeController,
        OverviewHomeState,
        WalletPicker,
        WalletPickerCopy;
import 'package:silent/setup.dart';
import 'package:transactions/routes.dart';
import 'package:overview/setup.dart' show OverviewSynchronization;
import 'package:bull_payjoin/bull_payjoin.dart'
    show
        Payjoin,
        PayjoinPolicyAccess,
        PayjoinReceiver,
        PayjoinSender,
        PayjoinSessions;
import 'package:bb_mobile/overview_router.dart';
import 'package:overview/routes.dart';
import 'package:overview/catalogue.dart' show OverviewCatalogue;
import 'package:bull_ark/ark_foreground_setup.dart';
import 'package:bb_mobile/locator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart' show NetworkEnv;
import 'package:go_router/go_router.dart';
import 'package:get_it/get_it.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// The main router of the app. It is the root of the routing tree and contains
/// all the entry-level routes.
class AppRouter {
  static PreferredSizeWidget walletHomeAppBar() => PreferredSize(
    preferredSize: const Size.fromHeight(kToolbarHeight),
    child: Builder(
      builder: (context) {
        final networkBadge = switch (Settings.networkOf(context)) {
          NetworkEnv.regtest => 'REGTEST',
          NetworkEnv.testnet => 'TESTNET',
          NetworkEnv.signet => 'SIGNET',
          NetworkEnv.mainnet || null => null,
        };
        return WalletHomeAppBar(
          settingsTooltip: context.loc.settingsScreenTitle,
          onOpenSettings: () => SettingsNavigation.open(context),
          networkBadge: networkBadge,
          logoActivation: (
            label: SettingsLocalizations.of(context).onboardingBullBitcoin,
            onActivated: () => Settings.toggleSuperuserFromLogo(context),
          ),
          onLogoRemainingTaps: (remaining) =>
              Settings.notifySuperuserCountdown(context, remaining),
        );
      },
    ),
  );

  static Widget withBackupWarning(Widget child) =>
      ValueListenableBuilder<OverviewHomeState>(
        valueListenable: locator<OverviewHomeController>(),
        builder: (context, state, _) => BackupWarningOverlay(
          showWarning: state.backupWarning,
          onWarningShown: () =>
              unawaited(locator<OverviewHomeController>().verifyBackup()),
          onDismiss: locator<OverviewHomeController>().dismissBackupWarning,
          child: child,
        ),
      );

  static WalletPickerCopy _walletPickerCopy(BuildContext context) => (
    defaultBitcoinTitle: context.loc.globalDefaultBitcoinWalletLabel,
    defaultLiquidTitle: context.loc.globalDefaultLiquidWalletLabel,
    bitcoinDescription: context.loc.walletTypeBitcoinNetwork,
    liquidDescription: context.loc.walletTypeLiquidAndLightning,
    remoteDescription: context.loc.walletTypeWatchSigner,
    watchOnlyDescription: context.loc.walletTypeWatchOnly,
    unavailableLabel: context.loc.walletLoadFailed,
    silentTitle: context.loc.walletSpTitle,
    silentDescription: context.loc.walletSpExperimental,
  );

  static Widget _payWalletCards(
    BuildContext context,
    ValueChanged<({WalletKey key, String? label, bool isDefault})>? onSelected,
  ) => ValueListenableBuilder<OverviewHomeState>(
    valueListenable: locator<OverviewHomeController>(),
    builder: (context, state, _) => WalletPicker.localSigners(
      rows: state.rows,
      copy: _walletPickerCopy(context),
      onSelected: onSelected,
    ),
  );

  static int? _selectBalanceSat(BuildContext context, String walletId) {
    for (final row in locator<OverviewCatalogue>().snapshot.rows) {
      if (row.entry.key.id == walletId) return row.balanceSat?.toInt();
    }
    return null;
  }

  static Future<SilentFeature> mountSilent({
    required GetIt locator,
    required ReadSilentFingerprint readDefaultFingerprint,
    BullShareIdentifier? shareIdentifier,
  }) => SilentFeature.mount(
    preferences: locator(),
    secrets: locator(),
    readDefaultFingerprint: readDefaultFingerprint,
    readRouteAccess: (context) {
      final settings = Settings.readEnvironment(context);
      return (
        environment: settings.environment?.networkEnv,
        isSuperuser: settings.isSuperuser,
        isDevModeEnabled: settings.isDevModeEnabled,
      );
    },
    walletHomePath: WalletRoute.walletHome.path,
    openSend: SendNavigation.openSilent,
    shareIdentifier: shareIdentifier,
    watchFiat: BitcoinPriceFeature.watchFiatAmount,
    balanceBuilder: (context, balanceSat) => SilentWalletBalance(
      balanceSat: balanceSat,
      fiatBalance: HomeFiatBalance(
        balanceSat: balanceSat,
        onCurrencyChanged: Settings.changeDisplayCurrency,
        fieldManual: true,
      ),
    ),
  );
  static final GlobalKey<NavigatorState> rootNavigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'rootNav');

  static final exchangeSettingsHost = ExchangeSettingsHost(
    networkOf: Settings.networkOf,
    isSuperuser: Settings.isSuperuserOf,
    onOpenRecipients: (context) => context.pushNamed<void>(PayRoute.pay.name),
    onOpenTransactions: (context) =>
        TransactionsNavigation.openHistory(context, exchangeOnly: true),
    includeDefaultWallets: true,
  );

  static void exitExchange(BuildContext context) =>
      context.goNamed(WalletRoute.walletHome.name);

  static void customizeShortcuts(BuildContext context) =>
      context.pushNamed(SettingsRoute.shortcuts.routeName);

  /// The Exchange home's shortcuts, the same row and editor as Wallet
  /// Home over the exchange's own actions.
  static Widget _exchangeShortcuts(BuildContext context) => ShortcutsRow(
    cubit: locator<ShortcutsFeature>().exchangeShortcuts,
    onAction: (action) => _openExchangeShortcut(context, action),
    onCustomize: () =>
        context.pushNamed(SettingsRoute.exchangeShortcuts.routeName),
    unreadSupportMessages: ExchangeSessionScope.watchUnreadSupportMessages(
      context,
    ),
  );

  static void _openExchangeShortcut(BuildContext context, Shortcut action) {
    switch (action) {
      case Shortcut.buy:
        context.pushNamed<void>(BuyRoute.buy.name);
      case Shortcut.sell:
        context.pushNamed<void>(SellRoute.sell.name);
      case Shortcut.pay:
        context.pushNamed<void>(PayRoute.pay.name);
      case Shortcut.transfer:
        SwapNavigation.open(context);
      case Shortcut.history:
        TransactionsNavigation.openHistory(context);
      case Shortcut.support:
        Support.contactSupport(context);
      // As on Wallet Home, the chart replaces the balances.
      case Shortcut.priceHistory:
        unawaited(BitcoinPriceFeature.showChart(context));
      // Wallet Home only: never offered on the Exchange home.
      case Shortcut.map || Shortcut.exchange || Shortcut.toggleAmounts:
        break;
    }
  }

  static List<RouteBase> settingsChildren({
    required ShortcutsCubit Function() shortcuts,
    required ShortcutsCubit Function() exchangeShortcuts,
    required List<RouteBase> exchangeSettingsRoutes,
    required List<RouteBase> swapRecoveryRoutes,
    RouteBase? autoswapSettingsRoute,
    required List<RouteBase> accessRoutes,
    required List<RouteBase> backupRoutes,
    required List<RouteBase> walletRoutes,
    List<RouteBase> addressRoutes = const [],
    RouteBase? seedViewRoute,
  }) => [
    GoRoute(
      name: SettingsRoute.shortcuts.routeName,
      path: SettingsRoute.shortcuts.path,
      pageBuilder: (_, state) => ShortcutsCustomizationSheetPage(
        key: state.pageKey,
        name: SettingsRoute.shortcuts.routeName,
        cubit: shortcuts(),
      ),
    ),
    GoRoute(
      name: SettingsRoute.exchangeShortcuts.routeName,
      path: SettingsRoute.exchangeShortcuts.path,
      pageBuilder: (_, state) => ShortcutsCustomizationSheetPage(
        key: state.pageKey,
        name: SettingsRoute.exchangeShortcuts.routeName,
        cubit: exchangeShortcuts(),
      ),
    ),
    ...exchangeSettingsRoutes,
    ...swapRecoveryRoutes,
    ?autoswapSettingsRoute,
    ...accessRoutes,
    ...backupRoutes,
    ...walletRoutes,
    ...addressRoutes,
    const LogsFeature().route,
    ?seedViewRoute,
  ];

  static void _openShortcut(BuildContext context, Shortcut action) {
    switch (action) {
      case Shortcut.toggleAmounts:
        Settings.toggleAmountVisibility(context);
      case Shortcut.map:
        context.pushNamed(BtcMapFeature.routeName);
      case Shortcut.transfer:
        SwapNavigation.open(context);
      case Shortcut.history:
        TransactionsNavigation.openHistory(context);
      case Shortcut.support:
        Support.contactSupport(context);
      // As on the Exchange home, the chart replaces the balance.
      case Shortcut.priceHistory:
        unawaited(BitcoinPriceFeature.showChart(context));
      case Shortcut.pay:
        context.pushNamed(PayRoute.pay.name);
      case Shortcut.exchange:
        if (locator<Exchange>().currentAccess is ExchangeAccessDisabled) {
          unawaited(_activateExchange(context));
        } else {
          context.pushNamed(BullExchangeNavigation.dashboardName);
        }
      // Exchange home only: never offered on Wallet Home.
      case Shortcut.buy || Shortcut.sell:
        break;
    }
  }

  static bool _activatingExchange = false;

  static Future<void> _activateExchange(BuildContext context) async {
    if (_activatingExchange) return;
    _activatingExchange = true;
    final Result<void, ExchangeFailure> result;
    try {
      result = await locator<Exchange>().enableAccess();
    } finally {
      _activatingExchange = false;
    }
    if (!context.mounted) return;
    if (result case Err(:final failure)) {
      BullSnackBar.show(context, message: failure.toTranslated(context));
      return;
    }
    final signedIn = ExchangeAvailability.canManageAccount(
      locator<Exchange>().currentAccess,
    );
    if (signedIn) {
      context.pushNamed(BullExchangeNavigation.dashboardName);
    } else {
      context.goNamed(BullExchangeNavigation.authName);
    }
  }

  static BullExchangeFeature _mountExchange() => BullExchangeFeature.mount(
    exchange: () => locator<Exchange>(),
    preferences: () => locator<Preferences>(),
    isSuperuser: (context) => Settings.readEnvironment(context).isSuperuser,
    homePath: WalletRoute.walletHome.path,
    onExit: exitExchange,
    shortcuts: _exchangeShortcuts,
    settings: exchangeSettingsHost,
    purchases: (
      displayPreferences: () => locator<AmountDisplayPreferencesReader>(),
      inventory: () => locator<SecretsInventory>(),
      native: () => locator<Sync>(),
      fees: () => locator<Fees>(),
      payjoinSessions: () => locator<PayjoinSessions>(),
      payjoinReceiver: () => locator<PayjoinReceiver>(),
      payjoinPolicy: () => locator<PayjoinPolicyAccess>(),
      pollWallet: (id) => locator<OverviewSynchronization>().coordinator
          .pollWallet(id, isActive: () => true),
      transactions: () => locator<Transactions>(),
      bitcoinAsset: Assets.icons.btc.path,
      onClose: (context) => context.goNamed(WalletRoute.walletHome.name),
    ),
    payins: (
      exchange: () => locator<Exchange>(),
      preferences: () => locator<Preferences>(),
      inventory: () => locator<SecretsInventory>(),
      native: () => locator<Sync>(),
      spend: () => locator<Spend>(),
      fees: () => locator<Fees>(),
      payjoinPolicy: () => locator<PayjoinPolicyAccess>(),
      payjoinSender: () => locator<PayjoinSender>(),
      payjoinSessions: () => locator<PayjoinSessions>(),
      labels: () => locator<Labels>(),
      ui: (walletCards: _payWalletCards, openWalletHome: exitExchange),
    ),
  );

  static void _onBackupTestSucceeded(BuildContext context) {
    unawaited(locator<OverviewHomeController>().verifyBackup());
    router.goNamed(WalletRoute.walletHome.name);
  }

  static AnnouncementsFeature _mountAnnouncements() =>
      AnnouncementsFeature.mount(
        dismissals: locator<AnnouncementDismissals>(),
        isAppUpdateRequired: () => locator<OrderSwaps>().isAppUpdateRequired,
        watchAppUpdateRequired: () =>
            locator<OrderSwaps>().watchAppUpdateRequired(),
        openPayjoinSettings: (context) =>
            context.pushNamed(SettingsRoute.payjoinSettings.routeName),
      );

  static SendRoutes _mountSend() => SendFeature.mount(
    spend: locator<Spend>(),
    fees: locator<Fees>(),
    electrum: locator<Electrum>(),
    environment: locator<ActiveEnvironmentReader>(),
    goToWalletHome: (context) => context.goNamed(WalletRoute.walletHome.name),
    broadcastSuccessImage: BullBrandAssets.success,
    missingWalletRedirect: WalletRoute.walletHome.path,
    selectBalanceSat: _selectBalanceSat,
    payment: () => (
      inventory: locator<SecretsInventory>(),
      native: locator<Sync>(),
      synchronize: (key) => locator<ForegroundWalletSynchronization>()
          .executeKey(key, locator<WalletCatalogPort>()),
      finishedSyncs: locator<ElectrumSync>().finished.map((event) => event.key),
      readSignerDevice: (walletId) => locator<SignerDevices>().read(walletId),
      preferences: locator<Preferences>(),
      coins: locator<Coins>(),
      addresses: locator<AddressView>(),
      receive: locator<Receive>(),
      swaps: locator<Swaps>(),
      orders: locator<OrderSwaps>(),
      payjoin: locator<Payjoin>(),
      transactions: locator<Transactions>(),
      labels: locator<Labels>(),
      silent: locator<Silent>(),
    ),
    arkAccounts: () => locator.isRegistered<ArkAccountsFacade>()
        ? locator<ArkAccountsFacade>()
        : null,
    arkAvailability: () => locator.maybeGet<ArkForegroundHost>()?.availability,
    allowSilentPayments: () =>
        locator<SilentFeature>().experimental?.effective.value ?? false,
    openCoins: CoinsNavigation.replace,
    orderUnderReview: (order) => OrderSwapUnderReviewCard(orderSwap: order),
  );

  static GoRouter get router {
    if (!locator.isRegistered<GoRouter>()) {
      locator.registerLazySingleton<GoRouter>(
        () => _createRouter(
          exchange: _mountExchange(),
          announcements: _mountAnnouncements(),
          send: _mountSend(),
        ),
        dispose: (router) => router.dispose(),
      );
    }
    return locator<GoRouter>();
  }

  static bool _isUnknownRouteError(GoException? error) =>
      error?.message.startsWith('no routes for location:') ?? false;

  @visibleForTesting
  static Future<OnEnterResult> guardOnEnter(
    BuildContext context,
    GoRouterState current,
    GoRouterState next,
    GoRouter router, {
    required ExchangeRouteGuard exchangeGuard,
  }) {
    if (_isUnknownRouteError(next.error)) {
      return Future.value(const Allow());
    }
    return exchangeGuard.onEnter(context, current, next, router);
  }

  @visibleForTesting
  static String? resolveRedirect(
    BuildContext context,
    GoRouterState state, {
    required bool isArkDisabled,
    required String? Function(BuildContext, String) silentRedirect,
  }) {
    if (_isUnknownRouteError(state.error)) {
      return WalletRoute.walletHome.path;
    }
    final path = state.uri.path;
    if (arkHostPaths.contains(path) && isArkDisabled) {
      return WalletRoute.walletHome.path;
    }
    return silentRedirect(context, path);
  }

  static GoRouter _createRouter({
    required BullExchangeFeature exchange,
    required AnnouncementsFeature announcements,
    required SendRoutes send,
  }) {
    final exchangeGuard = ExchangeRouteGuard(
      navigatorKey: rootNavigatorKey,
      checkAvailability: locator<Exchange>().guardTradingEntry,
      resolveAccess: locator<Exchange>().resolveAccess,
      // The exchange settings routes are nested under the settings hub below.
      paths:
          ExchangeGuardedPaths.mounted +
          ExchangeGuardedPaths.settingsUnder(SettingsNavigation.homePath),
    );
    return GoRouter(
      refreshListenable: Listenable.merge([
        locator.maybeGet<ArkExperimental>()?.effective,
        locator<SilentFeature>().experimental?.effective,
      ]),
      navigatorKey: rootNavigatorKey,
      onEnter: (context, current, next, router) => guardOnEnter(
        context,
        current,
        next,
        router,
        exchangeGuard: exchangeGuard,
      ),
      initialLocation: WalletRoute.walletHome.path,
      // Breadcrumbs only — `enableAutoTransactions: false` skips the
      // performance/TTID instrumentation so we stay within the
      // error-reporting scope (consent-gated) rather than perf tracing.
      observers: [SentryNavigatorObserver(enableAutoTransactions: false)],
      redirect: (context, state) => resolveRedirect(
        context,
        state,
        isArkDisabled:
            locator.maybeGet<ArkExperimental>()?.effective.value == false,
        silentRedirect: locator<SilentFeature>().redirect,
      ),
      routes: [
        // An admitted regtest Ark profile serves the feature; others stay closed.
        ...(locator.isRegistered<ArkForegroundHost>()
            ? locator<ArkForegroundHost>().routes
            : createArkUnavailableRoutes()),
        ShellRoute(
          notifyRootObserver: true,
          builder: (context, state, child) {
            final location = state.uri.toString();
            final tabIndex =
                location.startsWith(BullExchangeNavigation.dashboardPath)
                ? 1
                : 0;

            final shell = PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) {
                context.goNamed(WalletRoute.walletHome.name);
              },
              child: withBackupWarning(
                WalletHomeScaffold(
                  // The app bar of the exchange tab is rendered by the
                  // ExchangeHomeView itself, as an overlay.
                  appBar: tabIndex == 0 ? walletHomeAppBar() : null,
                  body: child,
                ),
              ),
            );
            return locator<BitcoinPriceFeature>().provideEmbeddedChart(
              child: shell,
            );
          },
          routes: [
            OverviewRouter.walletHomeRoute(
              arkHost: locator.isRegistered<ArkForegroundHost>()
                  ? locator<ArkForegroundHost>()
                  : null,
              shortcuts: () => locator<ShortcutsFeature>().shortcuts,
              onShortcut: _openShortcut,
              onCustomizeShortcuts: customizeShortcuts,
              exchangePrompt: () => locator<ShortcutsFeature>().exchangePrompt,
              onActivateExchange: _activateExchange,
              watchUnreadSupportMessages:
                  ExchangeSessionScope.watchUnreadSupportMessages,
              networkWalletProvisioning:
                  locator.call<NetworkWalletProvisioning>,
              announcements: () => announcements.carousel(),
            ),
            ?exchange.dashboardRoute,
            ...exchange.routes,
          ],
        ),
        ?exchange.authRoute,
        ?exchange.supportChatRoute,
        locator<OnboardingFeature>().route,
        ...locator<AccessFeature>().routes.root,
        ...locator<ViewsFeature>().routes,
        OverviewRouter.walletDetailRoute(
          scopeWalletHistory: locator<TransactionsFeature>().scopeWalletHistory,
          loadCoinSummary: (id) => locator<Coins>().summary(id),
          onOpenCoins: (context, key) => CoinsNavigation.open(context, key),
        ),
        send.consolidation,
        SettingsFeature.mount(
          exchange: locator.call<Exchange>,
          settings: locator.call<Settings>,
          readFeeSourceLabel: locator<FeesFeature>().selectedSourceLabel,
          dataBackupAvailable: locator.isRegistered<BackupMetadataFeature>()
              ? locator<BackupMetadataFeature>().availability
              : null,
          appSettingsRoutes: locator<NetworkFeature>().routes.appSettings,
          status: locator<NetworkFeature>().status,
          childRoutes: settingsChildren(
            shortcuts: () => locator<ShortcutsFeature>().shortcuts,
            exchangeShortcuts: () =>
                locator<ShortcutsFeature>().exchangeShortcuts,
            swapRecoveryRoutes: locator<SwapFeature>().recoveryRoutes,
            autoswapSettingsRoute: locator<SwapFeature>().autoswapSettingsRoute,
            addressRoutes: [locator<AddressViewFeature>().route],
            accessRoutes: locator<AccessFeature>().routes.settings,
            seedViewRoute: locator<AllSeedViewFeature>().route,
            exchangeSettingsRoutes: exchange.settingsRoutes,
            backupRoutes: [
              BackupsFeature.mount(
                secrets: () => locator<Secrets>(),
                inventory: () => locator<SecretsInventory>(),
                environment: () => locator<ActiveEnvironmentReader>(),
                records: (_) => locator<RecoverBullWalletBackups>(),
                vaultStatus: (context) =>
                    locator<RecoverBullFacade>().status(context),
                successImage: BullBrandAssets.success,
                onTestSucceeded: _onBackupTestSucceeded,
                onExportTransactions: TransactionsNavigation.openExport,
                dataBackup: locator.isRegistered<BackupMetadataFeature>()
                    ? (context, {required restore}) =>
                          locator<BackupMetadataFeature>().page(
                            onClose: () => context.pop(),
                            startInRestore: restore,
                            onRestoreCompleted: () => context.pop(true),
                          )
                    : null,
                dataBackupSummary: locator.isRegistered<BackupMetadataFeature>()
                    ? locator<BackupMetadataFeature>().settingsSummary
                    : null,
                dataBackupChanges: locator.isRegistered<BackupMetadataFeature>()
                    ? locator<BackupMetadataFeature>().summary
                    : null,
                dataBackupAvailable:
                    locator.isRegistered<BackupMetadataFeature>()
                    ? locator<BackupMetadataFeature>().availability
                    : null,
              ).route,
            ],
            walletRoutes: [
              SettingsFeature.walletDetails(
                inventory: locator<SecretsInventory>(),
                devices: locator<SignerDevices>(),
                native: locator<Sync>(),
                swaps: locator<SwapStore>(),
                orders: locator<OrderSwaps>(),
                references: locator<SeedReferences>(),
                secrets: locator<Secrets>(),
                discover: (walletId) => locator<OverviewSynchronization>()
                    .coordinator
                    .discoverWallet(walletId),
                onDeleted: (context) {
                  unawaited(refreshMountedWallets());
                  context.goNamed(WalletRoute.walletHome.name);
                },
              ),
            ],
          ),
        ).route,
        ...locator<TransactionsFeature>().routes,
        locator<ReceiveFeature>().route,
        send.payment,
        locator<CoinsFeature>().route,
        ...locator<SwapFeature>().routes,
        ...exchange.buyRoutes,
        ...exchange.fundingRoutes,
        ?exchange.sellRoute,
        ?exchange.withdrawalRoute,
        ?exchange.payRoute,
        send.broadcastSignedTx,
        ...locator<SignersFeature>().routes,
        ?exchange.dcaRoute,
        ?exchange.autoBuy,
        ?exchange.limitOrderCreate,
        ?exchange.limitOrderDetails,
        send.replaceByFee,
        locator<Bip85Feature>().route,
        ...locator<NetworkFeature>().routes.root,
        ...locator<FeesFeature>().routes,
        ...locator<SilentFeature>().routes,
        ...locator<ImportFeature>().routes,
        locator<RecoverBullFeature>().route(
          copiedMessage: (context) => context.loc.copiedToClipboard,
          onRecovered: (context) {
            unawaited(refreshMountedWallets());
            router.goNamed(WalletRoute.walletHome.name);
          },
          onTested: _onBackupTestSucceeded,
          onOpenTorSettings: (context) =>
              NetworkNavigation.open(context, section: NetworkSection.tor),
          onOpenDataBackup: BackupsNavigation.openDataBackup,
          onOpenDataRestore: (context) =>
              BackupsNavigation.openDataBackup(context, restore: true),
        ),
        ...LabelEditorFeature.mount(labels: () => locator<Labels>()).routes,
        BtcMapFeature.route,
      ],
      errorBuilder: (context, state) => const RouteErrorView(),
    );
  }
}
