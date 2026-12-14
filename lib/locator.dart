import 'dart:io' show File;

import 'package:background_tasks/background_tasks.dart';
import 'package:transactions/transactions.dart' show Transactions;
import 'package:bull_ark/bull_ark.dart' show ArkTransferFacade;
import 'package:sync/write.dart'
    show ElectrumSync, ForegroundWalletSynchronization, WalletNativeRuntime;

import 'dart:async';

import 'package:ark/funding.dart';
import 'package:bull_exchange/bull_exchange.dart'
    show
        AccelerateTransactionListTile,
        BullExchangeNavigation,
        BuyRoute,
        showSinpeReceiptBottomSheet;

import 'package:backups/backups.dart';
import 'package:notifications/payment_store.dart' show PaymentNotifications;
import 'package:bull_recoverbull/storage.dart';
import 'package:bull_recoverbull/setup.dart';
import 'package:overview/setup.dart';
import 'package:overview/catalogue.dart';
import 'package:overview/detail.dart' show buildDetailBalanceCard;
import 'package:overview/overview.dart'
    show
        OngoingSwaps,
        OverviewAmountDisplay,
        OverviewHomeController,
        OverviewHomeState;
import 'package:startup/setup.dart';
import 'package:startup/startup.dart';
import 'package:provisioning/provisioning.dart';
import 'package:swaps/swaps.dart'
    show BoltzSwaps, SwapStartup, Swaps, SwapStore;
import 'package:secrets/storage.dart';
import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullFadingLinearProgress;
import 'package:bull_ui/pages.dart' show EyeToggle;
import 'package:bb_mobile/localization/app_localizations_context.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:material_ui/material_ui.dart'
    show AssetImage, Image, Theme, ValueListenableBuilder;
import 'package:bb_mobile/generated/flutter_gen/assets.gen.dart';
import 'package:wallet_import/setup.dart';
import 'package:labels/labels.dart';
import 'package:electrum/electrum.dart';
import 'package:secrets/bip85.dart';
import 'package:secrets/custody.dart';
import 'package:bip85/bip85.dart';
import 'package:all_seed_view/setup.dart';
import 'package:access/access.dart' show Access;
import 'package:bull_ark/ark_wallet_setup.dart';
import 'package:bull_payjoin/bull_payjoin.dart'
    show PayjoinLifecycle, PayjoinPolicyAccess;
import 'package:fees_feature/fees_feature.dart' show FeesFeature;
import 'package:swaps/order_swaps.dart';
import 'package:signers/storage.dart' show SignerDevices;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mempool/mempool.dart';
import 'package:fees/fees.dart';
import 'package:exchange/exchange.dart' show Exchange, ExchangePlatform;
import 'package:preferences/preferences.dart';
import 'package:network/network.dart'
    show
        ExternalTorProxyDiagnostic,
        ExternalTorProxyStatusAttention,
        NetworkFeature;
import 'package:bull_ark/ark_foreground_setup.dart';
import 'package:primitives/primitives.dart'
    show
        BitcoinNetwork,
        Err,
        Failure,
        NetworkCapabilities,
        NetworkCapability,
        Ok,
        SigningPolicy;
import 'package:electrum/setup.dart'
    show
        ElectrumDefaultsProvisioner,
        ElectrumServersPort,
        ReadElectrumPreferences,
        RegtestElectrumProfile;
import 'package:bb_mobile/background_entrypoint.dart';
import 'package:bb_mobile/apocalypse_gate.dart';
import 'package:bb_mobile/core_locator.dart';
import 'package:bb_mobile/native_runtime_setup.dart';
import 'package:settings/setup.dart' show SettingsRecoverBullBindings;
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_tor/tor.dart';
import 'package:settings/settings.dart';
import 'package:transactions/routes.dart';
import 'package:transactions/setup.dart';
import 'package:sync/sync.dart'
    show
        FrozenOutpoint,
        Wallet,
        SyncFailure,
        SyncStorageFailure,
        WalletConnectionPort,
        WalletKey,
        WalletCatalogPort;
import 'package:swap_feature/swap_feature.dart';
import 'package:address_view/address_view.dart';
import 'package:bb_mobile/address_view_setup.dart';
import 'package:access/setup.dart' show AccessFeature;
import 'package:views/setup.dart' show ViewsFeature;
import 'package:go_router/go_router.dart';
import 'package:overview/routes.dart';
import 'package:signers/routes.dart';
import 'package:scanning/scanning.dart';
import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:coins/coins.dart';
import 'package:coins/setup.dart';
import 'package:onboarding/setup.dart';
import 'package:bb_mobile/post_apocalypse_move_in.dart';
import 'package:bb_mobile/shrincsnet_swap_server_check.dart';
import 'package:receive/receive.dart' show Receive;
import 'package:receive/routes.dart' show ReceiveNavigation;
import 'package:receive/setup.dart' show ReceiveFeature;
import 'package:send/send.dart' show ReplaceByFee, SendNavigation;
import 'package:bull_quick_actions/setup.dart';
import 'package:silent/silent.dart';
import 'package:silent/setup.dart';
import 'package:post_apocalypse/post_apocalypse.dart'
    show
        PostApocalypse,
        PostApocalypseDefaultReceive,
        PostApocalypseStatefulSigning;
import 'package:post_apocalypse/setup.dart' show PostApocalypseFeature;
import 'package:bb_mobile/router.dart';
import 'package:swap_feature/setup.dart';
import 'package:get_it/get_it.dart';
import 'package:bull_logs/bull_logs.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:btc_map/btc_map.dart';
import 'package:path_provider/path_provider.dart';
import 'package:backup_metadata/backup_metadata.dart'
    show BackupMetadataNotReadyFailure;
import 'package:backup_metadata/setup.dart' show BackupMetadataFeature;
import 'package:secrets/secrets.dart' hide Language;
import 'package:spend/setup.dart' show SpendCatalog;
import 'package:spend/spend.dart' show Spend;

final GetIt locator = GetIt.instance;

/// Requests a mounted wallet refresh without recreating a catalog aggregate.
Future<void> refreshMountedWallets({bool user = false}) async {
  final home = locator<OverviewHomeController>();
  if (user) {
    await home.refresh();
    return;
  }
  home.refreshVisible();
  await home.waitForRefresh();
}

class AppLocator {
  /// Returns whether Apocalypse mode applies for the current developer and
  /// Post-Apocalypse activation state.
  @visibleForTesting
  static Future<bool> apocalypseApplies(GetIt services) async {
    final dev = await services<DeveloperEnvironmentReader>()
        .readDeveloperEnvironment();
    return switch (dev) {
      Ok(:final value) =>
        value.isSuperuser == true &&
            value.isDevModeEnabled == true &&
            NetworkCapabilities.supports(
              value.environment.bitcoinNetwork,
              NetworkCapability.p2mr,
            ) &&
            services.isRegistered<PostApocalypse>() &&
            services<PostApocalypse>().activated.value,
      Err() => false,
    };
  }

  /// Resolves the first usable Electrum URL for the active Bitcoin network, or
  /// `null` when none is available.
  @visibleForTesting
  static Future<String?> resolvePostApocalypseElectrumUrl(
    GetIt services,
  ) async {
    final env = await services<ActiveEnvironmentReader>()
        .readActiveEnvironment();
    final Environment activeEnv;
    switch (env) {
      case Ok(:final value):
        activeEnv = value;
      case Err():
        return null;
    }
    final servers = services.isRegistered<ElectrumServers>()
        ? services<ElectrumServers>()
        : services<Electrum>().servers;
    final network = switch (activeEnv) {
      Environment.mainnet => ElectrumServerNetwork.bitcoinMainnet,
      Environment.testnet => ElectrumServerNetwork.bitcoinTestnet,
      Environment.regtest => ElectrumServerNetwork.bitcoinRegtest,
    };
    final endpoints = await servers.fetch(network: network);
    switch (endpoints) {
      case Err():
        return null;
      case Ok(:final value):
        for (final endpoint in value) {
          final parsed = ElectrumServerUrl(endpoint.url);
          final uri = parsed.uri;
          final scheme = parsed.scheme.toLowerCase();
          if (uri == null || !uri.hasPort) continue;
          if (scheme != 'tcp' && scheme != 'ssl') continue;
          return Uri(scheme: scheme, host: uri.host, port: uri.port).toString();
        }
        return null;
    }
  }

  static Future<void> startWalletsAfterUnlock(GetIt locator) async {
    final startup = locator<ForegroundWalletStartup>();
    startup.confirmUnlock();
    await startup.start();
    locator<OverviewHomeController>().startBackupChecks();
    // A resume is a backup trigger of its own; the trigger is inert before the
    // user turned the feature on and without a journal.
    if (locator.isRegistered<BackupMetadataFeature>()) {
      unawaited(locator<BackupMetadataFeature>().trigger.onResumed());
    }
    if (locator.isRegistered<Apocalypse>()) {
      unawaited(locator<Apocalypse>().opened());
    }
    unawaited(locator<RecoverBullFacade>().checkAtColdStart());
  }

  /// Data backup: always composed, inert until the user turns it on and
  /// confirms a destination, an account and wallets. The setting is the
  /// selection kept in its encrypted journal: off by default, persistent.
  static void setupDataBackup(GetIt locator, {required String journalPath}) {
    final secrets = locator<Secrets>();
    final inventory = locator<SecretsInventory>();
    final silent = locator<SilentFeature>().metadata;
    final hashcover = locator<PostApocalypseFeature>().backupSource;
    final keys = secrets.databaseKeys(module: 'backup_metadata');
    final feature = BackupMetadataFeature.open(
      locator: locator,
      inventory: inventory,
      secrets: secrets,
      labels: locator<Labels>(),
      // Every metadata owner publishes a data-free "something committed"
      // signal; the run itself decides whether anything is pending.
      walletChanges: inventory.walletCatalogue.changes,
      bip85Changes: locator<Bip85Derivations>().changes,
      silentChanges: silent.setupChanges,
      journal: File(journalPath),
      journalKey: () async => switch (await keys.getOrCreate(name: 'journal')) {
        Ok(:final value) => value.pragma,
        Err() => null,
      },
      silent: silent,
      hashcover: hashcover,
      backupVerified: (fingerprint, _) async =>
          switch (await locator<RecoverBullWalletBackups>().projection(
            fingerprint,
          )) {
            Ok(:final value) =>
              value.physicalBackupTested || value.encryptedVaultTested,
            Err() => false,
          },
      // The alert's language is read when it is shown, never at composition.
      alertLocale: () async =>
          switch (await locator<Preferences>().readLanguage()) {
            Ok(:final value) => value?.locale,
            Err() => null,
          },
    );
    feature.trigger.start();
    locator.registerSingleton<BackupMetadataFeature>(
      feature,
      dispose: (value) => value.trigger.dispose(),
    );
  }

  /// Foreground-only composition. Headless setup never opens this database.
  static Future<void> setupRecoverBull(GetIt locator) async {
    await SettingsRecoverBullBindings.setup(locator);
    final wallets = RecoverBullWalletAdapter(
      locator<SecretsInventory>(),
      locator<DeveloperEnvironmentReader>(),
      locator<Secrets>(),
      locator<DefaultWalletProvisioning>(),
    );
    locator.registerSingleton<RecoverBullWalletPort>(wallets);
    final feature = await RecoverBullFeature.mount(
      secrets: locator<Secrets>(),
      wallets: locator<RecoverBullWalletPort>(),
      environment: locator<RecoverBullEnvironmentPort>(),
      permission: locator<RecoverBullPermissionPort>(),
      routes: locator<RecoverBullRoutePort>(),
      clients: locator<TorHttpClientFactory>(),
      inventory: locator<SecretsInventory>(),
      activeEnvironment: locator<ActiveEnvironmentReader>(),
      backups: locator<RecoverBullWalletBackups>(),
    );
    locator.registerSingleton<RecoverBullFeature>(
      feature,
      dispose: (value) => value.dispose(),
    );
    locator.registerSingleton<RecoverBullFacade>(feature.facade);
  }

  /// Call this in the `main` function **before** `runApp()`
  static Future<Result<void, Failure>> setup(
    GetIt locator, {
    required Future<Result<Labels, LabelFailure>> Function(
      Future<Result<List<FrozenOutpoint>, SyncFailure>> Function() listFreezes,
      Future<Result<void, SyncFailure>> Function(List<FrozenOutpoint>) freeze,
      Future<Wallet> Function(String) openWallet,
    )
    openLabels,
    required Future<Result<Electrum, ElectrumFailure>> Function(
      ReadElectrumPreferences readPreferences,
      Tor Function() tor,
    )
    openElectrum,
    required Future<Result<Preferences, PreferencesFailure>> Function()
    openPreferences,
    required Future<Result<Mempool, MempoolFailure>> Function(
      Tor Function() tor,
      TorHttpClientFactory http,
    )
    openMempool,
    Secrets? secrets,
    bool startPayjoinRecovery = true,
    bool startOrderSwapWatcher = true,
    bool startAutoswapWatcher = true,
    String? arkFundingDatabasePath,
    bool initializeArkFunding = false,
    RegtestElectrumProfile? regtestProfile,
    Future<Result<void, Failure>> Function(
      Preferences,
      ElectrumDefaultsProvisioner,
    )?
    prepareInitialNetwork,
  }) async {
    locator.enableRegisteringMultipleInstancesOfOneType();
    locator.registerSingleton(
      SignersFeature.mount(
        services: locator,
        writeNfc: (context, title, data, onSuccess) =>
            NfcBottomSheet.showWriteNfc(
              context: context,
              title: title,
              data: data,
              onSuccess: onSuccess,
            ),
      ),
    );

    // One instance per isolate; background tasks must not use its keystore.
    // Liquid signing removes its temporary children after use. Stale caches
    // contain blinding material, so keep them in the OS's non-backed-up cache.
    locator.registerLazySingleton<Secrets>(
      () =>
          secrets ??
          Secrets(
            scratchDirectory: () async => (await getTemporaryDirectory()).path,
            // Without a composed authority nothing has authenticated: locked.
            authority: locator.isRegistered<SessionAuthority>()
                ? locator<SessionAuthority>()
                : SessionAuthority(),
          ),
    );

    // One Ark funding authority for the app, opened before any repository:
    // Sync, ordinary signing and Ark Board funding must share this instance.
    // Without it the guard refuses signing on networks where Ark is admitted.
    final documents = await getApplicationDocumentsDirectory();
    final installation = await ArkInstallationState.inspect(
      documents: documents,
      fundingPath:
          arkFundingDatabasePath ?? '${documents.path}/ark-funding.sqlite',
    );
    locator.registerSingleton<ArkInstallationState>(installation);
    final arkFunding = arkFundingDatabasePath == null
        ? const Err<SqliteArkFundingReservations, SyncFailure>(
            SyncStorageFailure(),
          )
        : SqliteArkFundingReservations.open(
            arkFundingDatabasePath,
            foreground: true,
            initializeNew:
                initializeArkFunding && installation.wasNeverProvisioned,
          );
    locator.registerSingleton<ArkFundingSigningGuard>(
      ArkFundingSigningGuard(
        authority: switch (arkFunding) {
          Ok(:final value) => value,
          Err() => null,
        },
        installation: arkFundingDatabasePath == null ? null : installation,
      ),
    );
    if (arkFunding case Ok(:final value)) {
      locator.registerSingleton<SqliteArkFundingReservations>(
        value,
        dispose: (authority) => authority.close(),
      );
    }

    // Register core dependencies first
    await CoreLocator.registerDatasources(locator);
    final electrum = await openElectrum(
      () => locator<ConnectionPreferencesReader>().readConnectionPreferences(),
      () => locator<Tor>(),
    );
    if (electrum case Err(:final failure)) return Err(failure);
    CoreLocator.setupElectrum(
      locator,
      (electrum as Ok<Electrum, ElectrumFailure>).value,
    );
    // Lazy registrations only; storage is prepared before network repositories.
    // Note: since the WalletLocator repositories depend on ports for electrum servers,
    // we need to make sure the ports are registered before the repositories
    // This is a hack though as normally repositories should not depend on ports
    // The proper solution is to refactor the code to remove this dependency
    final labels = await CoreLocator.registerPorts(
      locator,
      openLabels: openLabels,
    );
    if (labels case Err(:final failure)) return Err(failure);
    final openedPreferences = await openPreferences();
    if (openedPreferences case Err(:final failure)) return Err(failure);
    final preferences =
        (openedPreferences as Ok<Preferences, PreferencesFailure>).value;
    if (prepareInitialNetwork case final prepare?) {
      var prepared = false;
      try {
        final result = await prepare(
          preferences,
          locator<ElectrumDefaultsProvisioner>(),
        );
        if (result case Err()) return result;
        prepared = true;
      } finally {
        if (!prepared) await preferences.close();
      }
    }
    final repositories = await CoreLocator.registerRepositories(
      locator,
      preferences: preferences,
      regtestProfile: regtestProfile,
    );
    if (repositories case Err()) return repositories;
    final mempool = await openMempool(
      () => locator<Tor>(),
      locator<TorHttpClientFactory>(),
    );
    if (mempool case Err(:final failure)) return Err(failure);
    locator.registerSingleton<Mempool>(
      (mempool as Ok<Mempool, MempoolFailure>).value,
      dispose: (value) async {
        final _ = await value.close();
      },
    );
    locator.registerLazySingleton(() {
      final preferences = SharedPreferencesAsync();
      return Fees.open(
        connections: locator<WalletConnectionPort>(),
        mempool: locator<Mempool>(),
        readPreference: preferences.getString,
        writePreference: preferences.setString,
      );
    });
    locator.registerSingleton(FeesFeature.mount(fees: () => locator<Fees>()));
    final swaps = await SwapEngineSetup.open(
      locator,
      inventory: locator<SecretsInventory>(),
    );
    if (swaps case Err()) return swaps;
    CoreLocator.registerUsecases(locator);
    mountPayjoin(locator, startRecovery: false);

    // Register feature-specific dependencies
    final inventory = locator<SecretsInventory>();
    locator.registerLazySingleton<OverviewSynchronization>(
      () => OverviewSynchronization.open(
        inventory: inventory,
        readInSession: inventory.readInSession,
        environment: locator<ActiveEnvironmentReader>(),
        catalog: () => locator<WalletCatalogPort>(),
        synchronize: locator<ForegroundWalletSynchronization>().execute,
        refreshRevisions: locator<WalletNativeRuntime>().refreshAll,
        swaps: () => locator<SwapActivity>(),
        silent: () => locator<Silent>(),
      ),
      dispose: (synchronization) => synchronization.close(),
    );
    locator.registerLazySingleton<SwapSyncPort>(
      () => locator<OverviewSynchronization>().swapPolling,
    );
    locator.registerLazySingleton<Spend>(
      () => Spend.open(
        sync: locator<WalletNativeRuntime>(),
        secrets: locator<Secrets>(),
        arkFunding: locator<ArkFundingSigningGuard>(),
        signingPolicy: locator<SigningPolicy>(),
        catalog: SpendCatalog.fromInventory(inventory),
      ),
    );
    locator.registerSingleton<AccessFeature>(
      AccessFeature.mount(
        services: locator,
        inventory: inventory,
        onUnlocked: (context) async {
          await startWalletsAfterUnlock(locator);
          if (!context.mounted) return;
          locator<StartupFeature>().completeUnlock(context);
          context.goNamed(WalletRoute.walletHome.name);
        },
        onBackUp: BackupsNavigation.open,
      ),
    );
    locator.registerSingleton<ViewsFeature>(
      ViewsFeature.mount(inventory: inventory, enabled: multiViewSupported),
    );
    locator.registerLazySingleton(
      () => StartupFeature.mount(
        preferences: locator(),
        secrets: locator(),
        inventory: inventory,
        repair: locator<DefaultWalletRepair>(),
        backupLookup: MainnetBackupLookup(
          inventory,
          locator<RecoverBullWalletBackups>(),
          () => locator<RecoverBullFacade>(),
        ),
        tor: locator<Tor>(),
        swapStartup: locator<SwapStartup>(),
      ),
    );
    locator.registerLazySingleton(
      () => OnboardingFeature.mount(
        defaultWallets: locator<DefaultWalletProvisioning>(),
        records: (_) => locator<RecoverBullWalletBackups>(),
        walletImport: locator<ImportFeature>(),
        onWalletReady: (context) {
          unawaited(refreshMountedWallets());
          context.goNamed(WalletRoute.walletHome.name);
        },
        languageOf: (context) =>
            Settings.languageOf(context) ?? Language.unitedStatesEnglish,
        changeLanguage: Settings.changeLanguage,
        logo: SuperuserTapUnlocker(
          child: Image.asset(Assets.logos.bbLogoWhite.path, height: 127),
        ),
        background: AssetImage(Assets.backgrounds.bgLong.path),
        encryptedBackupIcon: AssetImage(Assets.misc.encryptedVault.path),
        physicalBackupIcon: AssetImage(Assets.misc.physicalBackup.path),
      ),
    );
    final bip85 = inventory.bip85(locator<Secrets>());
    locator.registerSingleton<Bip85Derivations>(bip85);
    locator.registerSingleton(
      Bip85Feature.mount(
        derivations: bip85,
        inventory: inventory,
        preferences: locator<ActiveEnvironmentReader>(),
        lockChanges: inventory.lockedChanges,
      ),
    );
    registerNativeRuntime(
      locator,
      overview: () => locator<OverviewSynchronization>(),
    );
    locator.registerFactory<NetworkWalletProvisioning>(
      () => NetworkWalletProvisioning(
        settings: locator<DeveloperEnvironmentReader>(),
        inventory: locator<SecretsInventory>(),
        defaults: locator<DefaultWalletProvisioning>(),
        secrets: locator<Secrets>(),
      ),
    );
    mountAddressView(locator);
    // Inventory survives disabled routing and missing endpoint build defines.
    final _ = await prepareArkCustodyReferences(
      locator,
      initializeNew: initializeArkFunding && installation.wasNeverProvisioned,
    );
    final silent = AppRouter.mountSilent(
      locator: locator,
      readDefaultFingerprint: readSilentDefaultFromInventory(inventory),
    );
    locator.registerSingleton<SilentFeature>(
      silent,
      dispose: (feature) async {
        if (await feature.close() case Err()) {
          log.warning('Silent feature close did not release the live account');
        }
      },
    );
    locator.registerLazySingleton<Silent>(() => silent.silent);
    locator.registerLazySingleton<Apocalypse>(
      () => Apocalypse.open(applies: () => apocalypseApplies(locator)),
    );
    final postApocalypse = PostApocalypseFeature.mount(
      inventory: inventory,
      secrets: locator<Secrets>(),
      activeEnvironment: locator<ActiveEnvironmentReader>(),
      homePath: WalletRoute.walletHome.path,
      electrumUrl: () => resolvePostApocalypseElectrumUrl(locator),
      apocalypse: locator<Apocalypse>(),
      fees: locator<Fees>(),
      dataBackupEnabled: () => locator.isRegistered<BackupMetadataFeature>()
          ? locator<BackupMetadataFeature>().summary.value.enabled
          : null,
      openDataBackup: BackupsNavigation.openDataBackup,
      statefulSigning: () => locator<PostApocalypseStatefulSigning>(),
      moveInListenable: () => locator.isRegistered<OverviewHomeController>()
          ? locator<OverviewHomeController>()
          : null,
      onMoveIn: (context) =>
          locator.isRegistered<OverviewHomeController>() &&
              hasDefaultBitcoinWallet(locator<OverviewHomeController>().value)
          ? () {
              if (context.mounted) unawaited(openPostApocalypseMoveIn(context));
            }
          : null,
      onOtherReceive: (context) => ReceiveNavigation.open<void>(context),
      balanceCard: (context, balanceSat, isSyncing) => buildDetailBalanceCard(
        network: BitcoinNetwork.regtest,
        signer: WalletSigner.local,
        balanceSat: balanceSat,
        bitcoinBackground: AssetImage(Assets.backgrounds.bgSecureWallet.path),
        liquidBackground: AssetImage(Assets.backgrounds.bgInstantWallet.path),
        eyeToggle: locator.isRegistered<OverviewHomeController>()
            ? ValueListenableBuilder<OverviewHomeState>(
                valueListenable: locator<OverviewHomeController>(),
                builder: (context, state, _) => EyeToggle(
                  hideAmounts: state.hideAmounts,
                  showLabel: context.loc.walletShowAmountsTooltip,
                  hideLabel: context.loc.walletHideAmountsTooltip,
                  onChanged: (hide) => Settings.setAmountsHidden(context, hide),
                ),
              )
            : null,
        fiatBalance: (balanceSat) => HomeFiatBalance(
          onCurrencyChanged: Settings.changeDisplayCurrency,
          balanceSat: balanceSat,
        ),
        syncingIndicator: BullFadingLinearProgress(
          trigger: isSyncing,
          height: 3,
          backgroundColor: Theme.of(context).colorScheme.secondary,
          foregroundColor: Theme.of(context).colorScheme.primary,
        ),
      ),
      settingsIcon: (context) => Image.asset(
        Assets.icons.settingsLine.path,
        width: 24,
        height: 24,
        color: context.appColors.onSurface,
      ),
    );
    final activeEnvironment = locator<ActiveEnvironmentReader>();
    Future<void> claimOnActivate() async {
      try {
        if (!postApocalypse.postApocalypse.activated.value) return;
        final BitcoinNetwork network;
        switch (await activeEnvironment.readActiveEnvironment()) {
          case Ok(:final value):
            network = value.bitcoinNetwork;
          case Err():
            return;
        }
        switch (await postApocalypse.postApocalypse.wallet()) {
          case Ok(:final value):
            await postApocalypse.backupSource.claimOnce(network, value);
          case Err():
            return;
        }
      } on Exception {
        return;
      }
    }

    void onPostApocalypseActivated() {
      if (!postApocalypse.postApocalypse.activated.value) return;
      unawaited(claimOnActivate());
    }

    postApocalypse.postApocalypse.activated.addListener(
      onPostApocalypseActivated,
    );

    BitcoinNetwork? activeBitcoinNetwork = switch (await preferences
        .readActiveEnvironment()) {
      Ok(:final value) => value.bitcoinNetwork,
      Err() => null,
    };
    final environmentSubscription = preferences.environmentChangeStream.listen((
      event,
    ) {
      if (event case Ok(:final value)) {
        activeBitcoinNetwork = value.bitcoinNetwork;
      }
      unawaited(postApocalypse.refresh());
    });
    locator.registerSingleton<PostApocalypseFeature>(
      postApocalypse,
      dispose: (feature) async {
        await environmentSubscription.cancel();
        feature.postApocalypse.activated.removeListener(
          onPostApocalypseActivated,
        );
        feature.dispose();
      },
    );
    locator.registerLazySingleton<PostApocalypse>(
      () => postApocalypse.postApocalypse,
    );
    locator.registerLazySingleton<PostApocalypseDefaultReceive>(
      () => postApocalypse.defaultReceive,
    );
    locator.registerLazySingleton<PostApocalypseStatefulSigning>(
      () => PostApocalypseStatefulSigning(
        read: (network) => locator.isRegistered<BackupMetadataFeature>()
            ? locator<BackupMetadataFeature>().readHashcoverState(network)
            : Future.value(const Err(BackupMetadataNotReadyFailure())),
        confirm: (network, state) =>
            locator.isRegistered<BackupMetadataFeature>()
            ? locator<BackupMetadataFeature>().confirmHashcoverState(
                network,
                state,
              )
            : Future.value(const Err(BackupMetadataNotReadyFailure())),
        source: postApocalypse.backupSource,
      ),
    );
    locator.registerLazySingleton<SigningPolicy>(
      () => ApocalypseSigningPolicy(
        apocalypse: locator<Apocalypse>(),
        postApocalypse: locator<PostApocalypse>(),
      ),
    );
    await postApocalypse.refresh();
    Stream<bool> watchExchangeOffer({required bool onlyWhileOff}) =>
        locator<Exchange>().watchActivationOffer(
          platform: ExchangePlatform.current,
          currentSuperuser: () => locator<Settings>().isSuperuser,
          superuserChanges: locator<Settings>().watchSuperuser(),
          onlyWhileOff: onlyWhileOff,
        );
    locator.registerLazySingleton<QuickActionsFeature>(
      () => QuickActionsFeature.mount(
        isIOS: ExchangePlatform.current == ExchangePlatform.ios,
        warning: log.warning,
        exchangeVisible: () => locator<Exchange>().watchTradingVisibility(
          platform: ExchangePlatform.current,
          superuserChanges: locator<Settings>().watchSuperuser(),
        ),
        exchangeEntry: () => watchExchangeOffer(onlyWhileOff: false),
        exchangeOffered: () => watchExchangeOffer(onlyWhileOff: true),
      ),
      dispose: (feature) => feature.close(),
    );
    locator.registerSingleton(
      BackgroundSchedule.open(dispatcher: backgroundTasksHandler),
    );
    locator.registerLazySingleton(
      () => Settings.open(
        preferences: locator<Preferences>(),
        electrum: locator<ElectrumDefaultsProvisioner>(),
        exchange: locator<Exchange>(),
        silent: locator<Silent>(),
        payjoin: locator<PayjoinPolicyAccess>(),
        backgroundSchedule: locator<BackgroundSchedule>(),
        notificationChannelId: PaymentNotifications.channelId,
      ),
      dispose: (settings) => settings.close(),
    );
    const LogsFeature().setup(locator);
    BtcMapFeature.setup(locator);
    locator.registerLazySingleton<BitcoinPriceFeature>(
      () => BitcoinPriceFeature.mount(
        environment: locator<ActiveEnvironmentReader>(),
        amountDisplay: locator<AmountDisplayPreferencesReader>(),
        display: locator<RuntimeDisplayPreferencesReader>(),
      ),
    );
    final native = locator<WalletNativeRuntime>();
    final electrumSync = locator<ElectrumSync>();
    OverviewSynchronization overviewSync() =>
        locator<OverviewSynchronization>();
    locator.registerSingleton(
      TransactionsFeature.mount(
        locator,
        inventory: inventory,
        loadWallet: (key) => locator<WalletNativeRuntime>().loadWallet(key),
        findDescriptor: (key) => locator<WalletCatalogPort>().find(key),
        synchronize: (descriptor) =>
            locator<ForegroundWalletSynchronization>().execute(descriptor),
        events: WalletHistoryEvents.foreground(
          revisions: native.changes,
          finished: electrumSync.finished,
          watchSyncPassActivity: () =>
              overviewSync().coordinator.syncPassActivity,
          isSyncPassActive: () => overviewSync().coordinator.isSyncPassActive,
        ),
        syncStarted: () => electrumSync.started.map((key) => key.id),
        syncFinished: () => electrumSync.finished.map((event) => event.key.id),
        orderSwaps: () => locator<OrderSwaps>(),
        pollSettlement: (id, {required isActive}) =>
            overviewSync().coordinator.pollWallet(id, isActive: isActive),
        actions: TransactionUiActions(
          openExchange: (context) =>
              context.goNamed(BullExchangeNavigation.dashboardName),
          openWalletHome: (context) =>
              context.goNamed(WalletRoute.walletHome.name),
          refreshWallets: (context) =>
              locator<OverviewHomeController>().refresh(),
          accelerateOrder: (context, orderId) => AccelerateTransactionListTile(
            orderId: orderId,
            onTap: () => context.pushNamed(
              BuyRoute.buyAccelerate.name,
              pathParameters: {'orderId': orderId},
            ),
          ),
          showReceipt: showSinpeReceiptBottomSheet,
          accelerateWalletTransaction: (context, transaction) =>
              ReplaceByFee.openForTransaction(
                context,
                walletId: transaction.walletId,
                txId: transaction.txId,
                network: transaction.network,
                feeSat: transaction.feeSat,
                vsize: transaction.vsize,
              ),
          addressViewer: (address, {required style, required color}) =>
              AddressViewer(address, style: style, color: color),
          orderSwapUnderReview: (orderSwap) =>
              OrderSwapUnderReviewCard(orderSwap: orderSwap),
        ),
        scope: (child) => ActiveNetworkScope(child: child),
      ),
    );
    locator.registerSingleton(
      ReceiveFeature.mount(
        locator,
        rootNavigatorKey: AppRouter.rootNavigatorKey,
        inventory: inventory,
        loadWallet: (key) => locator<WalletNativeRuntime>().loadWallet(key),
        readSigner: locator<SignerDevices>().read,
        poll: (id, {required isActive}) =>
            overviewSync().coordinator.pollWallet(id, isActive: isActive),
        refreshAfterLightningPayment: () =>
            locator<OverviewHomeController>().refresh(),
        orderSwaps: () => locator<OrderSwaps>(),
        createOrder: ({required wallet, required amountSat, note}) =>
            locator<SwapFeature>().createReceiveOrder(
              wallet: wallet,
              amountSat: amountSat,
              note: note,
            ),
        // Resolved on use: Settings depends on Exchange, registered below.
        setPayjoinEnabled: (enabled, {required requestConsent}) =>
            locator<Settings>().setPayjoinReceiveEnabled(
              enabled,
              requestConsent: requestConsent,
            ),
        openHome: (context) => context.goNamed(WalletRoute.walletHome.name),
        openPayjoinSettings: (context) =>
            context.pushNamed(SettingsRoute.payjoinSettings.name),
        orderSwapUnderReview: (order) =>
            OrderSwapUnderReviewCard(orderSwap: order),
      ),
    );
    locator.registerLazySingleton(
      () => CoinsFeature.mount<WalletKey>(
        inventory: inventory,
        loadWallet: locator<WalletNativeRuntime>().loadWallet,
        readFrozenOutpoints: native.readFrozenOutpoints,
        freezeWalletOutpoints: native.freezeWalletOutpoints,
        unfreezeOutpoints: native.unfreezeOutpoints,
        labels: locator<Labels>(),
        preferences: locator<AmountDisplayPreferencesReader>(),
        poll: (id) =>
            overviewSync().coordinator.pollWallet(id, isActive: () => true),
        watchRevisions: (id) => native.changes
            .map((revision) => revision.stamp.key.id)
            .where((walletId) => walletId == id),
        watchStartedSyncs: (id) => electrumSync.started
            .map((key) => key.id)
            .where((walletId) => walletId == id),
        watchFinishedSyncs: (id) => electrumSync.finished
            .map((event) => event.key.id)
            .where((walletId) => walletId == id),
        walletId: (wallet) => wallet.id,
        missingWalletRedirect: WalletRoute.walletHome.path,
        onSend: (context, wallet, outpoints) => unlessSendingOff(
          context,
          () => SendNavigation.openSelected(context, wallet, outpoints),
          walletId: wallet.id,
        ),
        onSweep: (context, wallet, outpoints) => unlessSendingOff(
          context,
          () => SendNavigation.openSweep(context, wallet, outpoints),
          walletId: wallet.id,
        ),
      ),
    );
    locator.registerLazySingleton<Coins>(() => locator<CoinsFeature>().coins);
    locator.registerSingleton(
      SwapFeature.mount(
        swaps: locator<Swaps>(),
        orders: locator<OrderSwaps>(),
        inventory: inventory,
        sync: locator<WalletNativeRuntime>(),
        synchronize: (key) => locator<ForegroundWalletSynchronization>()
            .executeKey(key, locator<WalletCatalogPort>()),
        finished: locator<ElectrumSync>().finished.map((event) => event.key),
        signerDevices: () => locator<SignerDevices>(),
        preferences: locator<Preferences>(),
        fees: locator<Fees>(),
        spend: locator<Spend>(),
        addresses: locator<AddressView>(),
        receive: locator<Receive>(),
        labels: locator<Labels>(),
        transactions: locator<Transactions>(),
        scheduler: () => locator<SwapSyncPort>(),
        ark: () => locator.isRegistered<ArkTransferFacade>()
            ? locator<ArkTransferFacade>()
            : null,
        sendingOff: locator<Apocalypse>().sendingOff,
        destinations: () {
          final network = activeBitcoinNetwork;
          if (!postApocalypse.postApocalypse.activated.value ||
              network == null) {
            return const [];
          }
          return [postApocalypse.destination(network)];
        },
      ),
      dispose: (feature) => feature.dispose(),
    );
    locator.registerLazySingleton<SwapActivity>(() => locator<SwapFeature>());
    locator.registerLazySingleton(
      () => AllSeedViewFeature.mount(
        secrets: locator<Secrets>(),
        inventory: inventory,
        preferences: locator<ActiveEnvironmentReader>(),
        references: locator<SeedReferences>(),
        swaps: locator<BoltzSwaps>(),
        access: const Access(),
      ),
    );

    locator.registerSingleton(
      NetworkFeature.mount(
        services: locator,
        silent: locator<Silent>(),
        apocalypse: locator<Apocalypse>(),
        preferences: locator<Preferences>(),
        inventory: inventory,
        readBackup: (id) => locator<RecoverBullWalletBackups>().read(id),
      ),
    );

    locator.registerLazySingleton(
      () => ImportFeature.mount(
        preferences: locator<Preferences>(),
        servers: locator<ElectrumServersPort>(),
        secrets: locator<Secrets>(),
        inventory: inventory,
        admission: locator<ParentCustodyAdmissionPort>(),
        accounts: locator<WalletProvisioning>(),
        networkOf: Settings.networkOf,
        onImported: (context) {
          unawaited(refreshMountedWallets());
          context.goNamed(WalletRoute.walletHome.name);
        },
        onExit: (context) => context.goNamed(WalletRoute.walletHome.name),
        qrIllustration: AssetImage(Assets.misc.qRPlaceholder.path),
      ),
    );

    WalletNativeRuntime walletRuntime() => locator<WalletNativeRuntime>();
    final balances = ForegroundBalanceStartup.mount(
      runtime: walletRuntime,
      inventory: inventory,
      preferences: locator<Preferences>(),
    );
    locator.registerSingleton(
      ForegroundWalletStartup(
        initialize: () => walletRuntime().initialize(),
        balances: balances,
        startWatchers: () {
          locator<SilentFeature>().startForegroundWatchers();
          locator<SwapFeature>().start(
            watchOrders: startOrderSwapWatcher,
            watchAutoswap: startAutoswapWatcher,
          );
          SwapEngineSetup.followEnvironment(locator);
        },
        payjoin: startPayjoinRecovery
            ? () => locator<PayjoinLifecycle>()
            : null,
        engines: SessionEngines([
          if (startPayjoinRecovery)
            SessionEngine(
              name: 'payjoin',
              suspend: () => locator<PayjoinLifecycle>().suspend(),
              resume: () {
                locator<PayjoinLifecycle>().reopen();
                unawaited(locator<PayjoinLifecycle>().resume());
              },
            ),
          SessionEngine(
            name: 'swaps',
            suspend: () => locator<Swaps>().suspend(),
            resume: () => locator<Swaps>().resume(),
          ),
          SessionEngine(
            name: 'swap-watchers',
            suspend: () => locator<SwapFeature>().suspend(),
            resume: () => locator<SwapFeature>().resume(),
          ),
          SessionEngine(
            name: 'silent',
            suspend: () => locator<SilentFeature>().suspend(),
            resume: () => locator<SilentFeature>().resume(),
          ),
          SessionEngine(
            name: 'ark',
            suspend: () => locator.isRegistered<ArkForegroundHost>()
                ? locator<ArkForegroundHost>().suspend()
                : Future<void>.value(),
            resume: () {
              if (!locator.isRegistered<ArkForegroundHost>()) return;
              final host = locator<ArkForegroundHost>()..reopen();
              unawaited(host.resume());
            },
          ),
        ]),
      ),
      dispose: (startup) => startup.dispose(),
    );
    final catalogue = OverviewCatalogue.mount(
      balances: balances.observation,
      inventory: inventory,
    );
    locator.registerSingleton(catalogue, dispose: (value) => value.close());
    final torProxy = ExternalTorProxyDiagnostic(
      locator<TorProxyPreferencesReader>(),
      locator<Tor>(),
    );
    locator.registerSingleton<OverviewHomeController>(
      OverviewHomeController(
        catalogue: CatalogueHomeSource(catalogue),
        sync: CoordinatedHomeSync(overviewSync().coordinator),
        amountDisplay: OverviewAmountDisplay(
          locator<AmountDisplayPreferencesReader>(),
        ),
        ongoingSwaps: OngoingSwaps(locator<SwapStore>()),
        swapActivity: locator<SwapActivity>(),
        swapServerCheck: ShrincsnetSwapServerCheck(
          SwapHomeServerCheck(locator<BoltzSwaps>()),
          locator<ActiveEnvironmentReader>(),
        ),
        readBackupWarning: () => BackupsFeature.readWarningNeeded(
          locator<RecoverBullFacade>().backupWarningNeeded,
        ),
        readPhysicalBackup: (key) async {
          return switch (await locator<RecoverBullWalletBackups>().read(
            key.id,
          )) {
            Ok(:final value) => value?.physicalBackupTested ?? false,
            Err() => null,
          };
        },
        proxyNeedsAttention: () async =>
            (await torProxy.check()).needsSettingsAttention,
        silentHome: SilentHomeObservation(locator<Silent>()),
        syncStarted: electrumSync.runsStarted.map(
          (event) => (key: event.key, runId: event.runId),
        ),
        syncFinished: electrumSync.finished.map((event) => event.key),
        electrumResults: ElectrumSyncResult.watch(electrumSync.finished).map(
          (result) => (
            key: result.key,
            runId: result.runId,
            isLiquid: result.isLiquid,
            success: result.success,
          ),
        ),
        extraBalanceSat: locator<PostApocalypse>().balanceSat,
        extraBalanceActive: locator<PostApocalypse>().activated,
      ),
      dispose: (controller) => controller.close(),
    );
    return const Ok(null);
  }
}
