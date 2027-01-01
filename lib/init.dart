import 'package:startup/setup.dart' show AppBlocObserver, StartupFeature;
import 'package:labels/labels.dart';
import 'package:labels/migration.dart';
import 'package:electrum/electrum.dart';
import 'package:electrum/migration.dart';

import 'dart:async';
import 'dart:io';

import 'package:announcements/migration.dart';
import 'package:announcements/setup.dart' show AnnouncementDismissals;
import 'package:bb_mobile/storage_owner_manifest.dart';
import 'package:bull_payjoin/migration.dart';
import 'package:bull_recoverbull/migration.dart';
import 'package:swap_feature/swap_feature.dart' show SwapNavigation;
import 'package:swaps/migration.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:secrets/migration.dart' show SecretsImport;
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart';
import 'package:signers/storage.dart';
import 'package:bb_mobile/wallet_inventory_setup.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:mempool/migration.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, Failure, LiquidNetwork;
import 'package:shortcuts/setup.dart';
import 'package:background_tasks/wallet_jobs.dart';
import 'package:notifications/payment_store.dart' show PaymentNotificationStore;
import 'package:startup/startup.dart';

import 'package:bull_recoverbull/bull_recoverbull.dart';

import 'package:bull_ark/ark_foreground_setup.dart';
import 'package:bull_ark/bull_ark.dart'
    show ArkFailure, ArkFeatureStorageFailure;
import 'package:bull_ark/ark_wallet_setup.dart'
    show arkBoardFundingBinding, SqliteArkFundingReservations;
import 'package:sync/sync.dart' show Sync, SyncReason;
import 'package:overview/overview.dart' show OverviewHomeController;
import 'package:overview/routes.dart' show WalletRoute;
import 'package:bb_mobile/generated/flutter_gen/assets.gen.dart' show Assets;
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:material_ui/material_ui.dart' show Image;
import 'package:fees/fees.dart';
import 'package:sync/setup.dart'
    show ForegroundWalletSynchronization, WalletCatalogPort;
import 'package:background_tasks/background_tasks.dart' show BackgroundSchedule;
import 'package:bb_mobile/background_entrypoint.dart';
import 'package:preferences/preferences.dart' show Environment, Preferences;
import 'package:preferences/statistics.dart' show PreferencesStatisticsNetwork;
import 'package:settings/setup.dart' show StartupNetwork;
import 'package:screen_privacy/screen_privacy.dart';
import 'package:preferences/migration.dart';
import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:bull_reporting/bull_reporting.dart';
import 'package:bull_reporting/statistics.dart';
import 'package:network/network.dart'
    show NetworkPrivacy, OnionAddress, OnionService, OnionSetup;
import 'package:network/setup.dart';
import 'package:bb_mobile/locator.dart';
import 'package:bb_mobile/native_libraries.dart';
import 'package:bull_payjoin/bull_payjoin.dart' show payjoinDatabaseFilename;
import 'package:exchange/exchange.dart' show Exchange;
import 'package:exchange/migration.dart' show ExchangeCredentialImport;
import 'package:exchange/setup.dart' show ExchangeCredentialStorage;
import 'package:wizard/wizard.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:btc_map/btc_map.dart';
import 'package:bull_pricer/bull_pricer.dart';
import 'package:bull_tor/tor.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

@visibleForTesting
List<LegacyImportParticipant> unifiedNetworkStorageParticipants({
  required File orderSwapsFile,
  required BoltzCutover boltz,
  required PayjoinCutover payjoin,
  required RecoverBullCutover recoverBull,
}) => [
  OrderSwapsStore.participant(orderSwapsFile),
  boltz.participant,
  payjoin.participant,
  recoverBull.participant,
];

class Bull {
  static Future<Result<void, Failure>> init({
    Future<void> Function(LegacyImportFailure)? retryStorage,
    Future<void> Function(InventoryRecoveryRequired)? blockedInventory,
    StartupProgressController? progress,
    WizardFeature? wizard,
    // First-run network chosen by the caller. It goes through the same
    // guarded path as the wizard's pending choice and wins over it.
    Environment? initialNetwork,
  }) async {
    final startupWizard = wizard ?? WizardFeature.mount();
    final bullDirectory = await getApplicationDocumentsDirectory();

    await initializeLogging(
      directory: bullDirectory,
      reporter: const ReportLoggerAdapter(),
    );
    const reportingDsn =
        'https://b6a8d5134da043eda72f231891c6e51a@cc.bullbitcoin.com/1';
    await Report.prepareStartupContext();
    await initFlutterRustBridgeDependencies();

    // Foreground only: background tasks never read a price, and must not open
    // the pricer's database while the app may be upgrading it.
    await Pricer.init(
      databasePath: p.join(bullDirectory.path, 'pricer.sqlite'),
    );

    await BtcMapFeature.initialize();

    // The Locator setup might depend on the initialization of the libraries above
    //  so it's important to call it after the initialization
    final support = await getApplicationSupportDirectory();
    final legacy = LegacySourceStore(
      source: LegacySource(
        File(p.join(bullDirectory.path, 'bullbitcoin_sqlite.sqlite')),
        SqliteDatabase.currentSchemaVersion,
      ),
      create: SqliteDatabase.new,
    );
    final mempoolFile = File(
      p.join(support.path, 'databases', 'mempool.sqlite'),
    );
    final electrumFile = File(
      p.join(support.path, 'databases', 'electrum.sqlite'),
    );
    final labelsFile = File(p.join(support.path, 'databases', 'labels.sqlite'));
    final announcementsFile = File(
      p.join(support.path, 'databases', 'announcements.sqlite'),
    );
    final orderSwapsFile = File(
      p.join(support.path, 'databases', 'order_swaps.sqlite'),
    );
    File destination(String owner) =>
        File(p.join(support.path, 'databases', '$owner.sqlite'));
    File standalone(String name) => File(p.join(bullDirectory.path, name));
    final boltz = BoltzCutover(
      file: destination('swaps'),
      standalone: standalone('boltz_swaps.sqlite'),
      warning: log.warning,
      executor: Secrets.databaseOpener<LegacyImportFailure>(
        file: destination('swaps'),
        module: 'swaps',
        name: 'main',
        schema: BoltzCutover.schema,
        deferred: const LegacyImportDeferred(),
        unavailable: const LegacyImportUnavailable(),
      ),
    );
    final payjoin = PayjoinCutover(
      file: destination('payjoin'),
      standalone: standalone(payjoinDatabaseFilename),
      warning: log.warning,
      executor: Secrets.databaseOpener<LegacyImportFailure>(
        file: destination('payjoin'),
        module: 'payjoin',
        name: 'main',
        schema: PayjoinCutover.schema,
        deferred: const LegacyImportDeferred(),
        unavailable: const LegacyImportUnavailable(),
      ),
    );
    final recoverBull = RecoverBullCutover(
      file: destination('recoverbull'),
      standalone: standalone('recoverbull.sqlite'),
    );
    final preferencesFile = File(
      p.join(support.path, 'databases', 'preferences.sqlite'),
    );
    // One authority for the isolate: the inventory grants and revokes it,
    // `Secrets` and every handle it issues follow it.
    final sessionAuthority = SessionAuthority();
    locator.registerSingleton<SessionAuthority>(sessionAuthority);
    final secrets = Secrets(
      scratchDirectory: () async => (await getTemporaryDirectory()).path,
      authority: sessionAuthority,
    );
    final signerKeys = secrets.databaseKeys(module: 'signers');
    final secretsFile = destination('secrets');
    final signersFile = destination('signers');
    final exchangeFile = destination('exchange');
    final mempoolImport = MempoolImport(
      file: mempoolFile,
      defaultServers: {
        BitcoinNetwork.mainnet: MempoolLegacyDefaults.bbMempoolUrlPath,
        BitcoinNetwork.testnet: MempoolLegacyDefaults.testnetMempoolUrlPath,
        LiquidNetwork.mainnet: MempoolLegacyDefaults.bbLiquidMempoolUrlPath,
        LiquidNetwork.testnet:
            MempoolLegacyDefaults.bbLiquidMempoolTestnetUrlPath,
      },
      retainRuntimeStore: true,
    );
    final cutover = StorageCutover(
      directory: Directory(p.join(support.path, 'storage-coordination')),
      legacy: legacy,
      expectedOwners: storageOwnerManifest,
      destinationFamilies: [
        for (final owner in storageOwnerManifest)
          File(p.join(support.path, 'databases', '$owner.sqlite')),
      ],
      participants: [
        AnnouncementsStore.participant(announcementsFile, warning: log.warning),
        ...unifiedNetworkStorageParticipants(
          orderSwapsFile: orderSwapsFile,
          boltz: boltz,
          payjoin: payjoin,
          recoverBull: recoverBull,
        ),
        SecretsImport(file: secretsFile),
        signersWalletMetadataImport(file: signersFile, keys: signerKeys),
        PreferencesImport(
          file: preferencesFile,
          defaultRecoverBullServerUrl: recoverBullDefaultServerUrl,
          readStandalonePermission: () async =>
              (await readLegacyRecoverBullPermission(recoverBull.standalone))
                  .mapErr((_) => const LegacyImportUnavailable()),
        ),
        mempoolImport,
        ElectrumImport(file: electrumFile),
        LabelsImport(file: labelsFile),
        ExchangeCredentialImport(file: exchangeFile, secrets: secrets),
      ],
    );
    final admittedInventory =
        await admitInventory<RuntimeAdmission, SecretsInventory>(
          prepare: () => cutover.prepare(observer: progress?.observe),
          openInventory: (admission) async {
            locator.registerSingleton<RuntimeAdmission>(
              admission,
              dispose: (value) => value.close(),
            );
            return openWalletInventory(
              locator,
              admission: admission,
              legacy: legacy.source,
              authority: sessionAuthority,
              inventoryFile: secretsFile,
              signersFile: signersFile,
              signerKeys: signerKeys,
              recoverBull: recoverBull,
            );
          },
          release: (admission) async {
            try {
              await locator.reset();
            } finally {
              await admission.close();
            }
          },
          retryStorage: retryStorage,
          blockedInventory: blockedInventory,
          onOpened: progress?.inventoryOpened,
          onAttempt: progress?.inventoryAttempt,
          onFailed: progress?.inventoryFailed,
        );
    if (admittedInventory case Err(:final failure)) return Err(failure);
    final (:admission, :inventory) =
        (admittedInventory
                as Ok<
                  AdmittedInventory<RuntimeAdmission, SecretsInventory>,
                  Failure
                >)
            .value;
    var initialized = false;
    try {
      final protection = await inventory.isProtected();
      if (protection case Err(:final failure)) return Err(failure);
      final pinProtected = (protection as Ok<bool, SecretFailure>).value;
      final pendingNetwork = await startupWizard.readPendingNetwork();
      if (pendingNetwork case Err(:final failure)) return Err(failure);
      final selectedNetwork =
          initialNetwork ??
          (pendingNetwork as Ok<Environment?, WizardFailure>).value;
      locator.registerSingleton(payjoin);
      final openedBoltz = await boltz.open(admission);
      if (openedBoltz case Err(:final failure)) return Err(failure);
      if (openedBoltz case Ok(:final value)) {
        locator.registerSingleton(
          value.database,
          dispose: (_) => value.handle.close(),
        );
      }
      // One Boltz owner serves every network; rows and blobs carry their own identity.
      final announcements = await AnnouncementsStore.open(
        announcementsFile,
        admission,
      );
      if (announcements case Err(:final failure)) return Err(failure);
      if (announcements case Ok(:final value)) {
        locator.registerSingleton<AnnouncementDismissals>(
          value,
          dispose: (_) => value.close(),
        );
      }
      final orderSwaps = await OrderSwapsStore.open(orderSwapsFile, admission);
      if (orderSwaps case Err(:final failure)) return Err(failure);
      if (orderSwaps case Ok(:final value)) {
        locator.registerSingleton(
          value.orders,
          dispose: (_) => value.handle.close(),
        );
      }
      // Existing-only: a store that is missing or unreadable after admission
      // blocks startup rather than reading as a signed-out user.
      final exchangeStorage = await ExchangeCredentialStorage.open(
        file: exchangeFile,
        admission: admission,
      );
      if (exchangeStorage case Err(:final failure)) return Err(failure);
      if (exchangeStorage case Ok(:final value)) {
        locator.registerSingleton<ExchangeCredentialStorage>(
          value,
          dispose: (_) => value.close(),
        );
      }
      final setup = await AppLocator.setup(
        locator,
        secrets: secrets,
        openLabels: (listFreezes, freeze, openWallet) => Labels.open(
          file: labelsFile,
          admission: admission,
          listAttributedFreezes: listFreezes,
          freezeAttributedOutpoints: freeze,
          openWallet: openWallet,
          readInSession: (read) => inventory.readInSession(read),
        ),
        openElectrum: (readPreferences, tor) => Electrum.open(
          file: electrumFile,
          admission: admission,
          readPreferences: readPreferences,
          tor: tor,
        ),
        openPreferences: () =>
            Preferences.open(file: preferencesFile, admission: admission),
        openMempool: (tor, http) async => openAdmittedMempool(
          participant: mempoolImport,
          admission: admission,
          tor: tor,
          torHttp: http,
        ),
        arkFundingDatabasePath: p.join(
          bullDirectory.path,
          'ark-funding.sqlite',
        ),
        initializeArkFunding: _arkProfileAdmitted && _arkInitializeNew,
        arkProfileAdmitted: _arkProfileAdmitted,
        prepareInitialNetwork: selectedNetwork == null
            ? null
            : (preferences, electrum) async {
                final result = await StartupNetwork.apply(
                  preferences: preferences,
                  electrum: electrum,
                  network: selectedNetwork.networkEnv,
                  superuserUnlocked: true,
                  developerConsent: true,
                  isProtected: inventory.isProtected,
                  hasWallets: inventory.hasWallets,
                  listSecrets: secrets.list,
                );
                if (result case Err(:final failure)) return Err(failure);
                return startupWizard.clearPendingNetwork();
              },
      );
      if (setup case Err()) return setup;
      final networkPrivacy = locator<NetworkPrivacy>();
      final pendingOnions = await startupWizard.readPendingOnions();
      if (pendingOnions case Err(:final failure)) return Err(failure);
      final onions = pendingOnions.fold((value) => value, (_) => null);
      OnionAddress? address(WizardServerChoice? choice) => choice == null
          ? null
          : (url: choice.url, enableSsl: choice.enableSsl);
      final preparedOnions = await networkPrivacy.prepareOnionSetup(
        electrum: address(onions?.electrum),
        mempool: address(onions?.mempool),
        savePending: (service, address) => startupWizard.updatePendingServer(
          electrum: service == OnionService.electrum,
          choice: address == null
              ? null
              : WizardServerChoice.tryCreate(
                  address.url,
                  enableSsl: address.enableSsl,
                ),
        ),
      );
      if (preparedOnions case Err(:final failure)) return Err(failure);
      final onionSetup = preparedOnions.fold((value) => value, (_) => null);
      if (onionSetup != null) {
        locator.registerSingleton<OnionSetup>(
          onionSetup,
          dispose: (value) => value.close(),
        );
      }
      if (!pinProtected) await locator<ForegroundWalletStartup>().start();
      // Custody inventory is already installed, independently of this profile.
      await _setupArkRegtestProfile();
      Bloc.observer = AppBlocObserver();

      // Flush wizard pending values (if any) to SQLite now that the
      // settings repository is available, then mark the wizard complete.
      final _ = await locator<Exchange>().resolveAccess();
      final applied = await startupWizard.applyPendingChoices(
        preferences: locator<Preferences>(),
        exchange: locator<Exchange>(),
      );
      if (applied case Err(:final failure)) return Err(failure);
      final privacySettings = await locator<Preferences>().fetch();
      if (privacySettings case Err(:final failure)) return Err(failure);
      if (privacySettings case Ok(:final value)) {
        ScreenCaptureProtection.instance.enabledByUser =
            value.screenCaptureProtectionEnabled;
      }
      await locator<ShortcutsFeature>().preload();
      AppLocator.setupDataBackup(
        locator,
        journalPath: p.join(
          support.path,
          'databases',
          'backup_metadata.sqlite',
        ),
      );
      // The wizard ran before this module existed: its Data backup choice is
      // stored now, before any flow reads the switch.
      await startupWizard.applyPendingDataBackup(
        apply: (enabled) => AppLocator.storeDataBackup(locator, enabled),
      );
      await AppLocator.setupRecoverBull(locator);
      if (!pinProtected) {
        locator<OverviewHomeController>().startBackupChecks();
        unawaited(locator<RecoverBullFacade>().checkAtColdStart());
      }
      final settings = locator<Preferences>();
      configureLogTorContext(
        () => loadTorDiagnosticContext(settings, locator<Tor>()),
      );
      try {
        await Statistics.instance.start(
          dsn: reportingDsn,
          network: PreferencesStatisticsNetwork(settings),
        );
      } on Exception {
        // Statistics are optional and must not block wallet startup.
      }
      // Last, under the setup animation: the app then opens on its first
      // destination instead of a loading screen.
      await locator<StartupFeature>().prepare();
      if (applied case Ok(value: final reportingVetoed)) {
        await Report.startAtBoot(
          dsn: reportingDsn,
          vetoed: reportingVetoed,
          readAuthoritativeConsent: () async =>
              switch (await settings.fetch()) {
                Ok(:final value) => value.isErrorReportingEnabled,
                Err() => false,
              },
        );
      }
      await Report.recordMigration();
      // Probe the staged servers through the network capability, off the critical path. A rejected value stays pending for the next launch.
      final applyOtherServers = startupWizard.applyPendingNetworkPrivacy(
        skipOnion: true,
        applyElectrumServer: (url, {required enableSsl}) async =>
            switch (await networkPrivacy.addElectrumServer(
              url: url,
              enableSsl: enableSsl,
            )) {
              Ok() => true,
              Err() => false,
            },
        applyMempoolServer: (url, {required enableSsl}) async =>
            switch (await networkPrivacy.setMempoolServer(
              url: url,
              enableSsl: enableSsl,
            )) {
              Ok() => true,
              Err() => false,
            },
      );
      if (onionSetup == null) {
        unawaited(applyOtherServers);
      } else {
        unawaited(onionSetup.start(after: applyOtherServers));
      }
      initialized = true;
      return const Ok(null);
    } finally {
      if (!initialized) {
        try {
          await locator.reset();
        } finally {
          await admission.close();
        }
      }
    }
  }

  static Future<void> startBackgroundWork() async {
    try {
      await prepareBackgroundWalletStores(
        openNotifications: () => locator<PaymentNotificationStore>().open(),
      );
    } on Exception {
      log.warning('Background wallet store preparation failed');
    }
    try {
      await locator<BackgroundSchedule>().apply();
    } on Exception {
      log.warning('Background schedule initialization failed');
    }
  }
}

/// Ark's regtest profile is independent of the shared regtest services.
/// Both URLs must be set; supplying just one silently leaves Ark unavailable.
/// BULL_ARK_REGTEST_INITIALIZE_NEW explicitly authorizes creating the account
/// registry and funding authority of a fresh, controlled profile.
const _arkUrl = String.fromEnvironment('BULL_ARK_REGTEST_URL');
const _arkEsploraUrl = String.fromEnvironment('BULL_ARK_REGTEST_ESPLORA_URL');
const _arkInitializeNew = bool.fromEnvironment(
  'BULL_ARK_REGTEST_INITIALIZE_NEW',
);

/// The point-of-sale server that gives the Ark wallet a Lightning address, and
/// the brand it is registered under there. Without both, the wallet settings
/// offer no Lightning address.
const _arkPosUrl = String.fromEnvironment('BULL_ARK_REGTEST_POS_URL');
const _arkPosBrand = String.fromEnvironment('BULL_ARK_REGTEST_POS_BRAND');
final _arkEndpoint = _arkProfileEndpoint(_arkUrl);
final _arkEsploraEndpoint = _arkProfileEndpoint(_arkEsploraUrl);
bool get _arkProfileAdmitted =>
    _arkEndpoint != null && _arkEsploraEndpoint != null;

Uri? _arkProfileEndpoint(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty &&
          !uri.hasQuery &&
          !uri.hasFragment &&
          (uri.scheme == 'http' || uri.scheme == 'https')
      ? uri
      : null;
}

/// Labels an address, or the transaction that pays it, that brings Ark funds into a wallet.
Future<Result<void, ArkFailure>> Function(
  String walletId, {
  String? address,
  String? transactionId,
})
_arkLabeller(LabelSystem system) => (walletId, {address, transactionId}) async {
  for (final entry in [
    if (address != null)
      NewLabel.addr(address: address, label: system.label, origin: walletId),
    if (transactionId != null)
      NewLabel.tx(
        transactionId: transactionId,
        label: system.label,
        origin: walletId,
      ),
  ]) {
    if (await locator<Labels>().store(entry) is Err) {
      return const Err(ArkFeatureStorageFailure());
    }
  }
  return const Ok(null);
};

Future<void> _setupArkRegtestProfile() async {
  final arkUrl = _arkEndpoint;
  final esploraUrl = _arkEsploraEndpoint;
  if (arkUrl == null || esploraUrl == null) return;
  await ArkForegroundHost.setup(
    locator,
    availability: locator<ArkExperimental>(),
    inventory: locator<SecretsInventory>(),
    boardFunding: () => arkBoardFundingBinding(
      authority: locator<SqliteArkFundingReservations>(),
      runtime: locator<Sync>(),
      inventory: locator<SecretsInventory>(),
      synchronize: (key) =>
          locator<ForegroundWalletSynchronization>().executeKey(
            key,
            locator<WalletCatalogPort>(),
            reason: SyncReason.manual,
          ),
      secrets: locator<Secrets>(),
      fees: locator<Fees>(),
      custody: locator<ParentCustodyAdmissionPort>(),
    ),
    arkUrl: arkUrl,
    primaryEsploraUrl: esploraUrl,
    initializeNew: _arkInitializeNew,
    posUrl: _arkPosBrand.isEmpty ? null : _arkProfileEndpoint(_arkPosUrl),
    posBrand: _arkPosBrand.isEmpty ? null : _arkPosBrand,
    dispatcher: backgroundTasksHandler,
    services: arkWalletAppServices(
      locator,
      labelExpiryPayout: _arkLabeller(LabelSystem.arkExpiryPayout),
      labelAutoswap: _arkLabeller(LabelSystem.arkAutoswap),
      labelExitFee: _arkLabeller(LabelSystem.arkExitFee),
      labelExit: _arkLabeller(LabelSystem.arkExit),
      confirmIcon: Image.asset(
        Assets.icons.rightArrow.path,
        height: 24,
        width: 24,
      ),
      onHome: (context) => context.goNamed(WalletRoute.walletHome.name),
      onBoard: (context) => unawaited(SwapNavigation.open(context)),
    ),
  );
}
