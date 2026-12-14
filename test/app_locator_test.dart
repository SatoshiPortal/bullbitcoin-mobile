import 'package:go_router/go_router.dart';
import 'package:apocalypse/apocalypse.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/setup.dart' show PostApocalypseFeature;
import 'package:swap_feature/swap_feature.dart';
import 'package:labels/testing.dart';
import 'package:electrum/testing.dart';
import 'package:preferences/testing.dart';
import 'package:mempool/testing.dart';
import 'package:ark/ark.dart';
import 'package:ark/funding.dart';
import 'package:bull_ark/ark_setup.dart';
import 'package:bull_ark/ark_wallet_setup.dart';
import 'package:bull_ark/ark_foreground_setup.dart';
import 'package:fees/fees.dart';
import 'package:sync/write.dart'
    show ForegroundWalletSynchronization, WalletNativeRuntime;
import 'package:secrets/custody.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart';
import 'package:spend/spend.dart';
import 'package:sync/sync.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';

import 'support/owner_databases.dart';
import 'support/inventory_fixture.dart';

import 'package:primitives/primitives.dart';
import 'package:drift/drift.dart' show Value;
import 'package:electrum/electrum.dart'
    show ElectrumFailure, ElectrumLoadFailure, ElectrumSaveFailure;
import 'package:electrum/setup.dart'
    show ElectrumDefaultsProvisioner, RegtestElectrumProfile;

import 'dart:io';

import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:legacy_storage/app_database_testing.dart';
import 'package:overview/setup.dart';
import 'package:overview/catalogue.dart';
import 'package:overview/overview.dart' show OverviewHomeController;
import 'package:silent/setup.dart';
import 'package:bb_mobile/locator.dart';
import 'package:startup/startup.dart';
import 'package:drift/native.dart';
import 'package:bull_tor/tor_adapter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:preferences/preferences.dart' hide Language;
import 'package:secrets/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:settings/setup.dart' show StartupNetwork;
import 'package:bull_payjoin/bull_payjoin.dart' show PayjoinLifecycle;
import 'package:background_tasks/background_tasks.dart'
    show backgroundSyncAvailable;
import 'package:background_tasks/wallet_jobs.dart' show WalletPaymentObserver;
import 'package:notifications/payment_store.dart' show PaymentNotificationStore;

import 'support/preferences_database.dart';
import '../packages/electrum/test/electrum_test_database.dart';

// Synthetic public PSBT; it contains no key or valid signature.
const publicFundingPsbt =
    'cHNidP8BAFICAAAAAQECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8gAAAAAAD9////'
    'AaCGAQAAAAAAFgAUIiIiIiIiIiIiIiIiIiIiIiIiIiIAAAAAAAEBH2iHAQAAAAAAFgAUMzMz'
    'MzMzMzMzMzMzMzMzMzMzMzMAAA==';
WalletKey get fundingKey => WalletKey(
  id: '[00112233/84h/1h/0h]:regtest',
  network: BitcoinNetwork.regtest,
);
WalletRevision get fundingStamp =>
    WalletRevision(key: fundingKey, generation: 1, revision: 1);
T sourceOk<T>(Result<T, SyncFailure> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final failure) => throw StateError('Unexpected ${failure.runtimeType}'),
};

Future<Result<Preferences, PreferencesFailure>> _openTestPreferences(
  SqliteDatabase legacy,
) async {
  final owner = await createPreferencesDatabase(copySettingsFrom: legacy);
  addTearDown(owner.close);
  return Ok(PreferencesTesting.fromDao(PreferencesDao(owner)));
}

class _SecureStorage extends FakeSecureStoragePlatform {
  final Fingerprint parent;
  int parentDeletes = 0;
  _SecureStorage(this.parent);

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) {
    if (key == 'seed_${parent.hex}') parentDeletes++;
    return super.delete(key: key, options: options);
  }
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
  int calls = 0;

  @override
  Future<void> initialize() async {
    calls++;
  }
}

class _FakeWalletConnectionPort implements WalletConnectionPort {
  final List<WalletConnection> connections;
  SyncFailure? refusal;
  int attempts = 0;

  _FakeWalletConnectionPort({this.connections = const [], this.refusal});

  @override
  Future<Result<T, SyncFailure>> run<T>({
    required Network network,
    required Future<Result<T, SyncFailure>> Function(WalletConnection)
    operation,
    required bool Function(SyncFailure) mayRetry,
  }) async {
    if (refusal case final err?) return Err(err);
    SyncFailure? lastFailure;
    for (final connection in connections) {
      attempts++;
      final result = await operation(connection);
      switch (result) {
        case Ok():
          return result;
        case Err(:final failure):
          lastFailure = failure;
          if (!mayRetry(failure)) return Err(failure);
      }
    }
    return Err(lastFailure ?? const SyncConnectionFailure());
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('foreground bootstrap does not open an unused legacy connection', () {
    final bootstrap = File('lib/init.dart').readAsStringSync();
    expect(bootstrap, isNot(matches(r'\blegacy\s*\.\s*open\s*\(')));
  });

  test(
    'initial network is applied before network services are mounted',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'initial-network-',
      );
      final previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(directory.path);
      FakeSecureStoragePlatform().install();
      SharedPreferences.setMockInitialValues({});
      final previousPreferences = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final database = SqliteDatabase(NativeDatabase.memory());
      final electrumDatabase = ElectrumTestDatabase(NativeDatabase.memory());
      final locator = GetIt.asNewInstance();
      registerTestOwnerDatabases(locator);
      final inventory = await InventoryFixture.compose(directory, locator);
      locator.registerSingleton<TorNativeInitializer>(_NativeTor());
      addTearDown(() async {
        await locator.reset();
        await inventory.close();
        await electrumDatabase.close();
        await database.close();
        PathProviderPlatform.instance = previousPaths;
        SharedPreferencesAsyncPlatform.instance = previousPreferences;
        await directory.delete(recursive: true);
      });
      var applied = false;
      final result = await AppLocator.setup(
        locator,
        openLabels: (listFreezes, freeze, openWallet) async => Ok(
          createLabelsForTesting(
            database: database,
            listAttributedFreezes: listFreezes,
            freezeAttributedOutpoints: freeze,
            openWallet: openWallet,
          ),
        ),
        openElectrum: (readPreferences, tor) async => Ok(
          createElectrumForTesting(
            database: electrumDatabase,
            readPreferences: readPreferences,
            tor: tor,
          ),
        ),
        openPreferences: () => _openTestPreferences(database),
        openMempool: (tor, http) async => Ok(
          createMempoolForTesting(database: database, tor: tor, torHttp: http),
        ),
        startPayjoinRecovery: false,
        startOrderSwapWatcher: false,
        startAutoswapWatcher: false,
        prepareInitialNetwork: (preferences, electrum) async {
          expect(locator.isRegistered<PayjoinLifecycle>(), isFalse);
          final secrets = locator<Secrets>();
          final selection = await StartupNetwork.apply(
            preferences: preferences,
            electrum: electrum,
            network: NetworkEnv.testnet,
            superuserUnlocked: true,
            developerConsent: true,
            isProtected: inventory.inventory.isProtected,
            hasWallets: inventory.inventory.hasWallets,
            listSecrets: secrets.list,
          );
          applied = selection is Ok;
          return selection;
        },
      );
      expect(result, isA<Ok>());
      final projection = locator<OverviewCatalogue>();
      expect(locator<OverviewCatalogue>(), same(projection));
      expect(projection.snapshot.status, OverviewCatalogueStatus.revoked);
      expect(applied, isTrue);
      expect(locator.isRegistered<PayjoinLifecycle>(), isTrue);
      final settings = await locator<Preferences>().fetch();
      expect(
        (settings as Ok<SettingsEntity, PreferencesFailure>).value.environment,
        Environment.testnet,
      );
      expect(locator.isRegistered<SqliteDatabase>(), isFalse);
    },
  );

  group('profile-independent Ark custody at restart', () {
    late Directory directory;
    late GetIt locator;
    late SqliteDatabase database;
    late ElectrumTestDatabase electrumDatabase;
    late InventoryFixture inventoryFixture;
    late PathProviderPlatform previousPaths;
    SharedPreferencesAsyncPlatform? previousPreferences;
    final parent = Fingerprint('00112233');
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('ark-root-custody-');
      previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(directory.path);
      FakeSecureStoragePlatform().install();
      SharedPreferences.setMockInitialValues({});
      previousPreferences = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      database = SqliteDatabase(NativeDatabase.memory());
      electrumDatabase = ElectrumTestDatabase(NativeDatabase.memory());
      locator = GetIt.asNewInstance();
      registerTestOwnerDatabases(locator);
      inventoryFixture = await InventoryFixture.compose(directory, locator);
      locator.registerSingleton<TorNativeInitializer>(_NativeTor());
    });
    tearDown(() async {
      await locator.reset();
      await inventoryFixture.close();
      await electrumDatabase.close();
      await database.close();
      PathProviderPlatform.instance = previousPaths;
      SharedPreferencesAsyncPlatform.instance = previousPreferences;
      await directory.delete(recursive: true);
    });
    Future<void> compose({
      bool initialize = false,
      bool startWatchers = false,
    }) async {
      expect(
        await AppLocator.setup(
          locator,
          openLabels: (listFreezes, freeze, openWallet) async => Ok(
            createLabelsForTesting(
              database: database,
              listAttributedFreezes: listFreezes,
              freezeAttributedOutpoints: freeze,
              openWallet: openWallet,
            ),
          ),
          openElectrum: (readPreferences, tor) async => Ok(
            createElectrumForTesting(
              database: electrumDatabase,
              readPreferences: readPreferences,
              tor: tor,
            ),
          ),
          openPreferences: () => _openTestPreferences(database),
          openMempool: (tor, http) async => Ok(
            createMempoolForTesting(
              database: database,
              tor: tor,
              torHttp: http,
            ),
          ),
          arkFundingDatabasePath: '${directory.path}/ark-funding.sqlite',
          initializeArkFunding: initialize,
          startPayjoinRecovery: false,
          startOrderSwapWatcher: startWatchers,
          startAutoswapWatcher: startWatchers,
        ),
        isA<Ok>(),
      );
    }

    Future<void> publishAccount() async {
      Directory('${directory.path}/ark').createSync();
      final registry = (SqliteArkAccountRegistry.open(
        '${directory.path}/ark/accounts.sqlite',
        foreground: true,
        initializeNew: true,
      ) as Ok<SqliteArkAccountRegistry, ArkFailure>).value;
      try {
        expect(
          await registry.publish(
            ArkAccountConfig(
              id: ArkAccountId(
                parent: parent,
                network: BitcoinNetwork.regtest,
                serverIdentity: 'http://ark.regtest',
              ),
              arkUrl: Uri.parse('http://ark.regtest'),
              primaryEsploraUrl: Uri.parse('http://chain.regtest'),
            ),
          ),
          isA<Ok>(),
        );
      } finally {
        registry.close();
      }
    }

    test('PIN protection defers Silent Payments and swap watchers', () async {
      final pin = DateTime.now().microsecondsSinceEpoch.toString();
      expect(await inventoryFixture.inventory.setCredential(pin), isA<Ok>());
      inventoryFixture.inventory.lock();
      await compose(startWatchers: true);
      final swap = locator<SwapFeature>();
      expect(swap.routes.map((route) => route.path), [
        '/swap',
        '/swap-settings',
      ]);
      expect(
        swap.routes.first.routes.cast<GoRoute>().map((route) => route.path),
        ['/swap/confirm'],
      );
      expect(swap.autoswapSettingsRoute.path, 'autoswap-settings');

      expect(locator<SilentFeature>().foregroundWatchersStarted, isFalse);
      expect(locator<SwapFeature>().isWatchingOrders, isFalse);
      expect(locator<SwapFeature>().isWatchingAutoswap, isFalse);

      expect(
        (await inventoryFixture.inventory.unlock(pin))
            .fold((value) => value.accepted, (_) => false),
        isTrue,
      );
      await locator<ForegroundWalletStartup>().start();
      expect(locator<SilentFeature>().foregroundWatchersStarted, isTrue);
      expect(locator<SwapFeature>().isWatchingOrders, isTrue);
      expect(locator<SwapFeature>().isWatchingAutoswap, isTrue);
    });

    test('profile initialization cannot recreate a lost registry over surviving custody', () async {
      final funding = sourceOk(
        SqliteArkFundingReservations.open(
          '${directory.path}/ark-funding.sqlite',
          foreground: true,
          initializeNew: true,
        ),
      );
      funding.close();
      Directory('${directory.path}/ark/native').createSync(recursive: true);
      await compose(initialize: true);
      await ArkForegroundHost.setup(
        locator,
        inventory: locator<SecretsInventory>(),
        boardFunding: () => arkBoardFundingBinding(
          authority: locator<SqliteArkFundingReservations>(),
          runtime: locator<WalletNativeRuntime>(),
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
        arkUrl: Uri.parse('http://ark.regtest'),
        primaryEsploraUrl: Uri.parse('http://chain.regtest'),
        initializeNew: true,
        dispatcher: dispatcher,
      );
      expect(locator<ArkForegroundHost>().dispatcher, same(dispatcher));
      expect(
        File('${directory.path}/ark/accounts.sqlite').existsSync(),
        isFalse,
      );
      expect(
        File('${directory.path}/ark/accounts.sqlite.initialized').existsSync(),
        isFalse,
      );
      final storage = _SecureStorage(parent)..install();
      final result = await locator<SeedReferences>().deleteUnreferenced(
        Secrets(
          authority: unlockedSessionAuthority(),
          scratchDirectory: () async => directory.path,
        ),
        parent,
      );
      expect(result, isA<Err>());
      expect(storage.parentDeletes, 0);
    });

    for (final scenario in [
      'confirmed Board',
      'receive only',
      'unreadable registry',
      'unreadable funding',
    ]) {
      test(
        '$scenario without endpoint defines cannot reach Secrets.trash',
        () async {
          await publishAccount();
          final path = '${directory.path}/ark-funding.sqlite';
          final funding = sourceOk(
            SqliteArkFundingReservations.open(
              path,
              foreground: true,
              initializeNew: true,
            ),
          );
          try {
            if (scenario == 'confirmed Board') {
              sourceOk(
                await funding.beginBoardRequest(
                  operationId: 'board',
                  accountIdentity: 'account',
                  sourceParent: parent,
                  key: fundingKey,
                  generation: 1,
                  context: 'context',
                ),
              );
              sourceOk(
                await funding.reserve(
                  key: fundingKey,
                  spend: UnsignedSpend(
                    revision: fundingStamp,
                    encoded: publicFundingPsbt,
                    inputs: decodeBitcoinPsbt(publicFundingPsbt).inputs,
                    owner: SpendOwner(protocol: 'ark', session: 'board'),
                  ),
                  context: 'context',
                ),
              );
              final tx = decodeBitcoinPsbt(publicFundingPsbt);
              final revision = WalletRevision(
                key: fundingKey,
                generation: 1,
                revision: 2,
              );
              sourceOk(
                await funding.observe(
                  fundingKey,
                  WalletTransactions.ready(
                    ChainTransactionList([
                      BitcoinTransaction(
                        txid: tx.txid,
                        feeSat: 200,
                        vsize: tx.vsize,
                        confirmationTime: 1700000000,
                        inputs: [],
                        outputs: [],
                        sentSat: 100200,
                        receivedSat: 0,
                        isExplicitlyRbf: false,
                      ),
                    ]),
                    revision,
                  ),
                  admittedRevision: revision,
                ),
              );
            }
            final custody = await funding.getCustodyFingerprints();
            expect(custody, isA<Ok>());
            expect((custody as Ok).value, isEmpty);
          } finally {
            funding.close();
          }
          if (scenario == 'unreadable registry') {
            File('${directory.path}/ark/accounts.sqlite')
                .writeAsStringSync('unreadable');
          }
          if (scenario == 'unreadable funding') {
            File(path).writeAsStringSync('unreadable');
          }
          await compose();
          final storage = _SecureStorage(parent)..install();
          final secrets = Secrets(
            authority: unlockedSessionAuthority(),
            scratchDirectory: () async => directory.path,
          );
          final result = await locator<SeedReferences>().deleteUnreferenced(
            secrets,
            parent,
          );
          expect(result, isA<Err<void, ParentCustodyFailure>>());
          expect(
            (result as Err<void, ParentCustodyFailure>).failure,
            scenario.startsWith('unreadable')
                ? isA<ParentCustodyInventoryFailure>()
                : isA<ParentCustodyReferencedFailure>(),
          );
          expect(
            storage.parentDeletes,
            0,
            reason: 'Secrets.trash must never delete the parent',
          );
          expect(locator.isRegistered<ArkForegroundHost>(), isFalse);
        },
      );
    }
    test(
      'never-provisioned ordinary regtest signing remains available',
      () async {
        await compose();
        expect(
          await locator<ArkFundingSigningGuard>().admit(
            walletId: fundingKey.id,
            network: fundingKey.network,
            unsignedPsbt: publicFundingPsbt,
          ),
          isA<Ok>(),
        );
        expect(Directory('${directory.path}/ark').existsSync(), isFalse);
        expect(
          File('${directory.path}/ark-funding.sqlite').existsSync(),
          isFalse,
        );
      },
    );
  });

  test(
    'fresh app composes wallet dependencies before starting SP watchers',
    () async {
      final directory = await Directory.systemTemp.createTemp('app_locator_');
      final previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(directory.path);
      FakeSecureStoragePlatform().install();
      SharedPreferences.setMockInitialValues({});
      final previousPreferences = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final database = SqliteDatabase(NativeDatabase.memory());
      final electrumDatabase = ElectrumTestDatabase(NativeDatabase.memory());
      final locator = GetIt.asNewInstance();
      registerTestOwnerDatabases(locator);
      final inventoryFixture = await InventoryFixture.compose(
        directory,
        locator,
      );
      final nativeTor = _NativeTor();
      locator.registerSingleton<TorNativeInitializer>(nativeTor);
      addTearDown(() async {
        await locator.reset();
        await inventoryFixture.close();
        await electrumDatabase.close();
        await database.close();
        PathProviderPlatform.instance = previousPaths;
        SharedPreferencesAsyncPlatform.instance = previousPreferences;
        await directory.delete(recursive: true);
      });

      final result = await AppLocator.setup(
        locator,
        openLabels: (listFreezes, freeze, openWallet) async => Ok(
          createLabelsForTesting(
            database: database,
            listAttributedFreezes: listFreezes,
            freezeAttributedOutpoints: freeze,
            openWallet: openWallet,
          ),
        ),
        openElectrum: (readPreferences, tor) async => Ok(
          createElectrumForTesting(
            database: electrumDatabase,
            readPreferences: readPreferences,
            tor: tor,
          ),
        ),
        openPreferences: () => _openTestPreferences(database),
        openMempool: (tor, http) async => Ok(
          createMempoolForTesting(database: database, tor: tor, torHttp: http),
        ),
        startPayjoinRecovery: false,
        startOrderSwapWatcher: false,
        startAutoswapWatcher: false,
      );
      expect(result, isA<Ok>());
      expect(locator.isRegistered<OverviewHomeController>(), isTrue);
      expect(locator.isRegistered<ForegroundWalletStartup>(), isTrue);
      expect(backgroundSyncAvailable, isFalse);
      expect(locator.isRegistered<WalletPaymentObserver>(), isFalse);
      expect(locator.isRegistered<PaymentNotificationStore>(), isFalse);
      await locator<ForegroundWalletStartup>().start();
      expect(nativeTor.calls, 1);
      const id = 'wpkh([01234567/84h/0h/0h])';
      final key = WalletKey(id: id, network: BitcoinNetwork.mainnet);
      final catalog = locator<WalletCatalogPort>();
      final spend = locator<Spend>();
      expect(await catalog.find(key), isA<Err>());
      expect(
        await inventoryFixture.inventory.registerWallet(
          const RegisteredWallet(
            id: id,
            secretFingerprint: null,
            masterFingerprint: '01234567',
            signer: 'none',
            network: 'bitcoinMainnet',
            xpub: 'xpub',
            externalDescriptor: 'wpkh([01234567/84h/0h/0h]xpub/0/*)',
            internalDescriptor: 'wpkh([01234567/84h/0h/0h]xpub/1/*)',
            label: null,
            birthday: null,
            isDefault: false,
          ),
        ),
        isA<Ok>(),
      );
      expect(await catalog.find(key), isA<Ok>());
      expect(await inventoryFixture.inventory.setCredential('1234'), isA<Ok>());
      inventoryFixture.inventory.lock();
      expect(await catalog.list(), isA<Err>());
      expect(
        await spend.validateBitcoinSelection(walletId: id),
        isA<Err<void, SpendFailure>>().having(
          (result) => result.failure,
          'locked inventory failure',
          isA<SpendUnavailableFailure>(),
        ),
      );
      expect(await inventoryFixture.inventory.unlock('1234'), isA<Ok>());
      expect(await catalog.find(key), isA<Ok>());
    },
  );
  for (final withProfile in [true, if (!RegtestProfile.isConfigured) false]) {
    test(
      withProfile
          ? 'regtest provisioning failure returns a typed Err before wallet runtime registration'
          : 'a saved regtest environment without a profile fails startup with a typed Err',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'app_locator_failure_',
        );
        final previousPaths = PathProviderPlatform.instance;
        PathProviderPlatform.instance = _Paths(directory.path);
        FakeSecureStoragePlatform().install();
        SharedPreferences.setMockInitialValues({});
        final database = SqliteDatabase(NativeDatabase.memory());
        final electrumDatabase = ElectrumTestDatabase(NativeDatabase.memory());
        final locator = GetIt.asNewInstance();
        registerTestOwnerDatabases(locator);
        final inventoryFixture = await InventoryFixture.compose(
          directory,
          locator,
        );
        locator.registerSingleton<TorNativeInitializer>(_NativeTor());
        addTearDown(() async {
          await locator.reset();
          await inventoryFixture.close();
          await electrumDatabase.close();
          await database.close();
          PathProviderPlatform.instance = previousPaths;
          await directory.delete(recursive: true);
        });
        await database.select(database.settings).get();
        await database
            .update(database.settings)
            .write(
              const SettingsCompanion(
                environment: Value('regtest'),
                isSuperuser: Value(true),
                isDevModeEnabled: Value(true),
              ),
            );
        if (withProfile) {
          await electrumDatabase.customStatement(
            "CREATE TRIGGER fail_boot_regtest BEFORE INSERT ON electrum_servers WHEN NEW.network = 'liquidRegtest' BEGIN SELECT RAISE(ABORT, 'fixture provisioning failure'); END",
          );
        }
        final result = await AppLocator.setup(
          locator,
          openLabels: (listFreezes, freeze, openWallet) async => Ok(
            createLabelsForTesting(
              database: database,
              listAttributedFreezes: listFreezes,
              freezeAttributedOutpoints: freeze,
              openWallet: openWallet,
            ),
          ),
          openElectrum: (readPreferences, tor) async => Ok(
            createElectrumForTesting(
              database: electrumDatabase,
              readPreferences: readPreferences,
              tor: tor,
            ),
          ),
          openPreferences: () => _openTestPreferences(database),
          openMempool: (tor, http) async => Ok(
            createMempoolForTesting(
              database: database,
              tor: tor,
              torHttp: http,
            ),
          ),
          startPayjoinRecovery: false,
          startOrderSwapWatcher: false,
          startAutoswapWatcher: false,
          regtestProfile: withProfile
              ? RegtestElectrumProfile(host: '127.0.0.1')
              : null,
        );
        expect(result, isA<Err<void, ElectrumFailure>>());
        expect(
          (result as Err<void, ElectrumFailure>).failure,
          withProfile ? isA<ElectrumSaveFailure>() : isA<ElectrumLoadFailure>(),
        );
        expect(locator.isRegistered<WalletCatalogPort>(), isFalse);
        expect(locator.isRegistered<WalletNativeRuntime>(), isFalse);
        expect(locator.isRegistered<OverviewHomeController>(), isFalse);
        expect(locator.isRegistered<OverviewSynchronization>(), isFalse);
        expect(locator.isRegistered<SilentFeature>(), isFalse);
        expect(
          await electrumDatabase.select(electrumDatabase.electrumServers).get(),
          isEmpty,
        );
        expect(
          await electrumDatabase
              .select(electrumDatabase.electrumSettings)
              .get(),
          isEmpty,
        );
      },
    );
  }

  test(
    'apocalypse applies stays false until PostApocalypse activates on regtest',
    () async {
      final dir = await Directory.systemTemp.createTemp('app_loc_applies_');
      final prevPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(dir.path);
      FakeSecureStoragePlatform().install();
      SharedPreferences.setMockInitialValues({});
      final prevPrefs = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final db = SqliteDatabase(NativeDatabase.memory());
      final edb = ElectrumTestDatabase(NativeDatabase.memory());
      final loc = GetIt.asNewInstance();
      registerTestOwnerDatabases(loc);
      final inv = await InventoryFixture.compose(dir, loc);
      loc.registerSingleton<TorNativeInitializer>(_NativeTor());
      addTearDown(() async {
        await loc.reset();
        await inv.close();
        await edb.close();
        await db.close();
        PathProviderPlatform.instance = prevPaths;
        SharedPreferencesAsyncPlatform.instance = prevPrefs;
        await dir.delete(recursive: true);
      });
      expect(
        await AppLocator.setup(
          loc,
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
          openPreferences: () => _openTestPreferences(db),
          openMempool: (t, h) async =>
              Ok(createMempoolForTesting(database: db, tor: t, torHttp: h)),
          startPayjoinRecovery: false,
          startOrderSwapWatcher: false,
          startAutoswapWatcher: false,
        ),
        isA<Ok>(),
      );
      expect(await AppLocator.apocalypseApplies(loc), isFalse);
      expect(
        await loc<Apocalypse>().checkServerStatus(),
        ApocalypseServerStatus.notApplicable,
      );
      expect(loc<Apocalypse>().state.value.applies, isFalse);
      expect(loc<SigningPolicy>(), isNot(isA<UnrestrictedSigningPolicy>()));
      expect([
        await loc<Preferences>().setIsSuperuser(true),
        await loc<Preferences>().setIsDevMode(true),
        await loc<Preferences>().setEnvironment(Environment.regtest),
        await loc<ElectrumDefaultsProvisioner>().prepareForegroundStorage(
          NetworkEnv.regtest,
          regtestProfile: RegtestElectrumProfile(host: '127.0.0.1'),
        ),
      ], everyElement(isA<Ok>()));
      await loc<PostApocalypseFeature>().refresh();
      expect(await AppLocator.apocalypseApplies(loc), isFalse);
      final connRes = await AppLocator.postApocalypseElectrum(
        loc<WalletConnectionPort>(),
      ).run(network: BitcoinNetwork.regtest, operation: (c) async => c);
      expect(
        connRes,
        isA<Ok<ElectrumConnection, PostApocalypseFailure>>().having(
          (r) => r.value.url,
          'url',
          'tcp://127.0.0.1:50000',
        ),
      );
      final fp = (await loc<Secrets>().import(
        words: '${'abandon ' * 11}about'.split(' '),
        language: Language.english,
      ) as Ok<Secret, SecretFailure>).value.id.hex;
      expect(
        await inv.inventory.registerWallet(
          RegisteredWallet(
            id: 'wpkh([$fp/84h/1h/0h]):regtest',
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
      expect(await loc<PostApocalypse>().activate(), isA<Ok>());
      expect(await AppLocator.apocalypseApplies(loc), isTrue);
    },
  );

  test('host wiring tracks PostApocalypse activation', () async {
    final dir = await Directory.systemTemp.createTemp('app_loc_total_');
    final prevPaths = PathProviderPlatform.instance,
        prevPrefs = SharedPreferencesAsyncPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    FakeSecureStoragePlatform().install();
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final db = SqliteDatabase(NativeDatabase.memory()),
        edb = ElectrumTestDatabase(NativeDatabase.memory());
    final loc = GetIt.asNewInstance();
    registerTestOwnerDatabases(loc);
    final inv = await InventoryFixture.compose(dir, loc);
    loc.registerSingleton<TorNativeInitializer>(_NativeTor());
    addTearDown(() async {
      await inv.close();
      await edb.close();
      await db.close();
      PathProviderPlatform.instance = prevPaths;
      SharedPreferencesAsyncPlatform.instance = prevPrefs;
      await dir.delete(recursive: true);
    });
    expect(
      await AppLocator.setup(
        loc,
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
        openPreferences: () => _openTestPreferences(db),
        openMempool: (t, h) async =>
            Ok(createMempoolForTesting(database: db, tor: t, torHttp: h)),
        startPayjoinRecovery: false,
        startOrderSwapWatcher: false,
        startAutoswapWatcher: false,
      ),
      isA<Ok>(),
    );
    addTearDown(loc.reset);
    expect(loc<OverviewHomeController>().value.totalSat, 0);
    final prefs = loc<Preferences>();
    expect(await prefs.setIsSuperuser(true), isA<Ok>());
    expect(await prefs.setIsDevMode(true), isA<Ok>());
    expect(await prefs.setEnvironment(Environment.regtest), isA<Ok>());
    await loc<PostApocalypseFeature>().refresh();
    final fp = (await loc<Secrets>().import(
      words: '${'abandon ' * 11}about'.split(' '),
      language: Language.english,
    ) as Ok<Secret, SecretFailure>).value.id.hex;
    final reg = await inv.inventory.registerWallet(
      RegisteredWallet(
        id: 'wpkh([$fp/84h/1h/0h]):regtest',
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
    );
    expect(reg, isA<Ok>());
    expect(await loc<PostApocalypse>().activate(), isA<Ok>());
    expect(loc<OverviewHomeController>().value.totalSat, isNull);
    expect(await prefs.setEnvironment(Environment.mainnet), isA<Ok>());
    await Future<void>.delayed(Duration.zero);
    await loc<PostApocalypseFeature>().refresh();
    expect(loc<OverviewHomeController>().value.totalSat, 0);
  });

  group('AppLocator.postApocalypseElectrum', () {
    test(
      'first server throwing falls back to second server and returns Ok',
      () async {
        final port = _FakeWalletConnectionPort(
          connections: const [
            WalletConnection(
              url: 'ssl://first.example:50002',
              timeout: Duration(seconds: 5),
              retry: 1,
              stopGap: 20,
              validateDomain: true,
            ),
            WalletConnection(
              url: 'ssl://second.example:50002',
              timeout: Duration(seconds: 10),
              retry: 2,
              stopGap: 20,
              validateDomain: true,
            ),
          ],
        );
        final seam = AppLocator.postApocalypseElectrum(port);
        final urls = <String>[];
        final res = await seam.run<String>(
          network: BitcoinNetwork.testnet,
          operation: (c) async {
            urls.add(c.url);
            if (urls.length == 1) throw Exception('first server down');
            return 'synced';
          },
        );
        expect(
          res,
          isA<Ok<String, PostApocalypseFailure>>().having(
            (r) => r.value,
            'value',
            'synced',
          ),
        );
        expect(port.attempts, 2);
        expect(urls, [
          'ssl://first.example:50002',
          'ssl://second.example:50002',
        ]);
      },
    );

    test(
      'forwards socks5, timeout, retry and validateDomain unchanged',
      () async {
        for (final validateDomain in [true, false]) {
          final port = _FakeWalletConnectionPort(
            connections: [
              WalletConnection(
                url: 'ssl://example.onion:50002',
                timeout: const Duration(seconds: 30),
                retry: 4,
                stopGap: 20,
                validateDomain: validateDomain,
                socks5: '127.0.0.1:9050',
              ),
            ],
          );
          final seam = AppLocator.postApocalypseElectrum(port);
          late ElectrumConnection seen;
          final res = await seam.run<void>(
            network: BitcoinNetwork.regtest,
            operation: (c) async {
              seen = c;
            },
          );
          expect(res, isA<Ok<void, PostApocalypseFailure>>());
          expect(seen.url, 'ssl://example.onion:50002');
          expect(seen.socks5, '127.0.0.1:9050');
          expect(seen.timeoutSecs, 30);
          expect(seen.retry, 4);
          expect(seen.validateDomain, validateDomain);
        }
      },
    );

    test('unauthorized returns PostApocalypseSyncFailure without calling operation', () async {
      final port = _FakeWalletConnectionPort(
        refusal: const SyncUnauthorizedNetworkFailure(),
      );
      final seam = AppLocator.postApocalypseElectrum(port);
      var calls = 0;
      final res = await seam.run<void>(
        network: BitcoinNetwork.regtest,
        operation: (_) async {
          calls++;
        },
      );
      expect(
        res,
        isA<Err<void, PostApocalypseFailure>>().having(
          (r) => r.failure,
          'failure',
          isA<PostApocalypseSyncFailure>(),
        ),
      );
      expect(calls, 0);
    });
  });
}

void dispatcher() {}
