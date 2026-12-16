import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:address_view/address_view.dart';
import 'package:announcements/setup.dart'
    show AnnouncementDismissals, Dismissal;
import 'package:apocalypse/apocalypse.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bb_mobile/locator.dart';
import 'package:bb_mobile/router.dart';
import 'package:bb_mobile/wallet_inventory_setup.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:bull_exchange/bull_exchange.dart'
    show ExchangeLocalizations, ExchangeSessionScope;
import 'package:bull_payjoin/bull_payjoin.dart' show PayjoinLifecycle;
import 'package:bull_payjoin/migration.dart';
import 'package:bull_pricer/bull_pricer.dart';
import 'package:bull_pricer/testing.dart';
import 'package:bull_quick_actions/bull_quick_actions.dart';
import 'package:bull_recoverbull/testing.dart';
import 'package:bull_tor/tor_adapter.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, bullUiLocalizationsDelegates;
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show QueryExecutor;
import 'package:drift/native.dart';
import 'package:electrum/setup.dart'
    show ElectrumDefaultsProvisioner, RegtestElectrumProfile;
import 'package:electrum/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/setup.dart' show ExchangeAccessLifecycle;
import 'package:exchange/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:labels/testing.dart';
import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mempool/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:overview/overview.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/setup.dart';
import 'package:preferences/preferences.dart' hide Language;
import 'package:preferences/testing.dart';
import 'package:primitives/primitives.dart';
import 'package:receive/setup.dart' show ReceiveLocalizations;
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:rust_bindings/testing.dart' show BullSdk;
import 'package:secrets/migration.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart';
import 'package:secrets/testing.dart';
import 'package:send/send.dart' show Consolidation;
import 'package:settings/settings.dart';
import 'package:settings/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:signers/storage.dart';
import 'package:startup/startup.dart' show ForegroundWalletStartup;
import 'package:swap_feature/generated/l10n/swap_localizations.dart';
import 'package:swap_feature/src/views/swap_confirm_view.dart';
import 'package:sync/protocol.dart' show InputReservationPort;
import 'package:sync/setup.dart' show ElectrumSync;
import 'package:sync/sync.dart';

import '../packages/electrum/test/electrum_test_database.dart';
import 'support/owner_databases.dart';
import 'support/preferences_database.dart';

Future<({RuntimeAdmission admission, SecretsInventory inventory})>
_composeOwners(Directory directory, GetIt services) async {
  File owner(String name) => File('${directory.path}/test-$name.sqlite');
  final secrets = Secrets(
    authority: unlockedSessionAuthority(),
    scratchDirectory: () async => directory.path,
  );
  final signerKeys = secrets.databaseKeys(module: 'signers');
  final legacyFile = owner('legacy');
  final source = SqliteDatabase(NativeDatabase(legacyFile));
  try {
    await source.customStatement('SELECT 1');
  } finally {
    await source.close();
  }
  final legacy = LegacySourceStore(
    source: LegacySource(legacyFile, SqliteDatabase.currentSchemaVersion),
    create: SqliteDatabase.new,
  );
  final recoverBull = recoverBullCutoverForTesting(
    file: owner('recoverbull'),
    standalone: File('${directory.path}/test-recoverbull-standalone.sqlite'),
  );
  final payjoinFile = owner('payjoin');
  final payjoin = PayjoinCutover(
    file: payjoinFile,
    standalone: File('${directory.path}/test-payjoin-standalone.sqlite'),
    executor: (_) =>
        () async =>
            Ok<QueryExecutor, LegacyImportFailure>(NativeDatabase(payjoinFile)),
  );
  services.registerSingleton<PayjoinCutover>(payjoin);
  final prepared = await StorageCutover(
    directory: Directory('${directory.path}/wallet-owner-coordination'),
    legacy: legacy,
    expectedOwners: const {'secrets', 'signers', 'recoverbull', 'payjoin'},
    participants: [
      recoverBull.participant,
      payjoin.participant,
      SecretsImport(file: owner('secrets')),
      signersWalletMetadataImport(file: owner('signers'), keys: signerKeys),
    ],
  ).prepare();
  final admission = switch (prepared) {
    Ok(:final value) => value,
    Err(:final failure) => fail('Cutover failed: ${failure.runtimeType}'),
  };
  services.registerSingleton<RuntimeAdmission>(admission);
  final authority = SessionAuthority();
  services.registerSingleton<SessionAuthority>(authority);
  final opened = await openWalletInventory(
    services,
    admission: admission,
    legacy: legacy.source,
    authority: authority,
    inventoryFile: owner('secrets'),
    signersFile: owner('signers'),
    signerKeys: signerKeys,
    recoverBull: recoverBull,
  );
  final inventory = switch (opened) {
    Ok(:final value) => value,
    Err(:final failure) => fail('Inventory failed: ${failure.runtimeType}'),
  };
  return (admission: admission, inventory: inventory);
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

class _MockAnnouncementDismissals extends Mock
    implements AnnouncementDismissals {}

class _MockConsolidation extends Mock implements Consolidation {}

class _MockSettingsCubit extends MockCubit<SettingsState>
    implements SettingsCubit {}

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

final class _LoopbackRegtestElectrum {
  final Isolate _isolate;
  final int port;

  _LoopbackRegtestElectrum._(this._isolate, this.port);

  static Future<_LoopbackRegtestElectrum> start({
    required Uint8List scriptPubkey,
    required int amountSat,
  }) async {
    final foreignScript = Uint8List.fromList([
      0x00,
      0x14,
      ...List.filled(20, 0xab),
    ]);
    final parentTx = _buildFundingTx(
      prevTxidReversed: List.filled(32, 0x11),
      prevVout: 0,
      scriptPubkey: foreignScript,
      amountSat: amountSat + 1000,
    );
    final parentTxid = _rhex(_sha256d(parentTx));
    final tx = _buildFundingTx(
      prevTxidReversed: _reversed(_bytes(parentTxid)),
      prevVout: 0,
      scriptPubkey: scriptPubkey,
      amountSat: amountSat,
    );
    final txid = _rhex(_sha256d(tx));
    final scriptHash = _rhex(_sha256(scriptPubkey));
    final genesis = _header(
      Uint8List(32),
      _reversed(
        _bytes(
          '4a5e1e4baab89f3a32518a88c31bc87f618f76673e2cc77ab2127b7afdeda33b',
        ),
      ),
      1296688602,
      2,
      bits: 0x207fffff,
    );
    final block1 = _header(
      _sha256d(genesis),
      _reversed(_bytes(parentTxid)),
      1296688603,
      0,
      bits: 0x207fffff,
    );
    final block2 = _header(
      _sha256d(block1),
      _reversed(_bytes(txid)),
      1296688604,
      1,
      bits: 0x207fffff,
    );
    final ready = ReceivePort();
    final isolate = await Isolate.spawn(_serve, [
      ready.sendPort,
      scriptHash,
      parentTxid,
      _hex(parentTx),
      txid,
      _hex(tx),
      [genesis, block1, block2],
    ]);
    final port = await ready.first as int;
    return _LoopbackRegtestElectrum._(isolate, port);
  }

  void close() => _isolate.kill(priority: Isolate.immediate);

  static Future<void> _serve(List<Object?> args) async {
    final ready = args[0] as SendPort;
    final scriptHash = args[1] as String;
    final parentTxid = args[2] as String;
    final parentTxHex = args[3] as String;
    final txid = args[4] as String;
    final txHex = args[5] as String;
    final headers = (args[6] as List).cast<Uint8List>();
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((socket) {
      socket.done.catchError((_) {});
      utf8.decoder.bind(socket).transform(const LineSplitter()).listen((line) {
        final request = jsonDecode(line);
        final response = request is List
            ? request
                  .map(
                    (r) => _answer(
                      r as Map,
                      scriptHash: scriptHash,
                      parentTxid: parentTxid,
                      parentTxHex: parentTxHex,
                      txid: txid,
                      txHex: txHex,
                      headers: headers,
                    ),
                  )
                  .toList()
            : _answer(
                request as Map,
                scriptHash: scriptHash,
                parentTxid: parentTxid,
                parentTxHex: parentTxHex,
                txid: txid,
                txHex: txHex,
                headers: headers,
              );
        socket.write('${jsonEncode(response)}\n');
      }, onError: (_) => socket.destroy());
    });
    ready.send(server.port);
  }

  static Map<String, Object?> _answer(
    Map request, {
    required String scriptHash,
    required String parentTxid,
    required String parentTxHex,
    required String txid,
    required String txHex,
    required List<Uint8List> headers,
  }) {
    final method = request['method'] as String;
    final params = (request['params'] as List?) ?? const [];
    final id = request['id'];
    final Object? result;
    switch (method) {
      case 'server.version':
        result = ['regtest-electrum', '1.4'];
      case 'server.ping':
        result = null;
      case 'blockchain.estimatefee':
        result = 0.0001;
      case 'blockchain.headers.subscribe':
        result = {'height': headers.length - 1, 'hex': _hex(headers.last)};
      case 'blockchain.block.header':
        final height = params[0] as int;
        result = _hex(headers[height]);
      case 'blockchain.block.headers':
        final start = params[0] as int;
        final selected = headers.skip(start).take(params[1] as int).toList();
        result = {
          'count': selected.length,
          'hex': selected.map(_hex).join(),
          'max': 2016,
        };
      case 'blockchain.scripthash.get_history':
        final hash = params[0] as String;
        result = hash == scriptHash
            ? [
                {'tx_hash': txid, 'height': 2},
              ]
            : <Map<String, Object>>[];
      case 'blockchain.transaction.get':
        final reqTxid = params[0] as String;
        if (reqTxid == txid) {
          result = txHex;
        } else if (reqTxid == parentTxid) {
          result = parentTxHex;
        } else {
          return {
            'jsonrpc': '2.0',
            'id': id,
            'error': {'code': -5, 'message': 'No such transaction'},
          };
        }
      case 'blockchain.transaction.get_merkle':
        final reqTxid = params[0] as String;
        result = {
          'block_height': reqTxid == parentTxid ? 1 : 2,
          'merkle': <String>[],
          'pos': 0,
        };
      default:
        return {
          'jsonrpc': '2.0',
          'id': id,
          'error': {'code': -32601, 'message': 'unsupported $method'},
        };
    }
    return {'jsonrpc': '2.0', 'id': id, 'result': result};
  }

  static Uint8List _buildFundingTx({
    required List<int> prevTxidReversed,
    required int prevVout,
    required Uint8List scriptPubkey,
    required int amountSat,
  }) {
    final amount = ByteData(8)..setUint64(0, amountSat, Endian.little);
    return (BytesBuilder()
          ..add([2, 0, 0, 0, 1])
          ..add(prevTxidReversed)
          ..add(_u32(prevVout))
          ..add([1, 0x51, 0xff, 0xff, 0xff, 0xff, 1])
          ..add(amount.buffer.asUint8List())
          ..addByte(scriptPubkey.length)
          ..add(scriptPubkey)
          ..add([0, 0, 0, 0]))
        .toBytes();
  }

  static Uint8List _header(
    Uint8List prev,
    Uint8List merkle,
    int time,
    int nonce, {
    required int bits,
  }) =>
      (BytesBuilder()
            ..add(_u32(1))
            ..add(prev)
            ..add(merkle)
            ..add(_u32(time))
            ..add(_u32(bits))
            ..add(_u32(nonce)))
          .toBytes();

  static Uint8List _sha256(List<int> b) =>
      Uint8List.fromList(sha256.convert(b).bytes);
  static Uint8List _sha256d(List<int> b) => _sha256(_sha256(b));
  static Uint8List _u32(int v) =>
      (ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List();
  static Uint8List _bytes(String hex) => Uint8List.fromList([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
  static Uint8List _reversed(Uint8List b) =>
      Uint8List.fromList(b.reversed.toList());
  static String _hex(List<int> b) =>
      b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  static String _rhex(List<int> b) => _hex(b.reversed.toList());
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
    'in post-apocalypse with funded app wallet, warning Migrate opens Confirm visible and on top',
    (tester) async {
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('apoc_warn_migrate_'),
      );
      if (dir == null) throw StateError('temp dir unavailable');
      final prevPaths = PathProviderPlatform.instance;
      final prevPrefs = SharedPreferencesAsyncPlatform.instance;
      PathProviderPlatform.instance = _Paths(dir.path);
      FakeSecureStoragePlatform().install();
      SharedPreferences.setMockInitialValues({});
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();

      await tester.runAsync(
        () => Pricer.init(databasePath: '${dir.path}/pricer.sqlite'),
      );
      FakePriceApi? priceApi;
      final db = SqliteDatabase(NativeDatabase.memory());
      final labelsDb = LabelsDatabase(NativeDatabase.memory());
      final edb = ElectrumTestDatabase(NativeDatabase.memory());
      PreferencesDatabase? prefsDb;
      GoRouter? router;
      _LoopbackRegtestElectrum? electrumServer;

      await locator.pushNewScopeAsync();
      registerTestOwnerDatabases(locator);
      final inv = await tester.runAsync(() => _composeOwners(dir, locator));
      if (inv == null) throw StateError('inventory unavailable');
      locator.registerSingleton<TorNativeInitializer>(_NativeTor());

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        router?.dispose();
        await tester.runAsync(() async {
          electrumServer?.close();
          if (locator.isRegistered<PayjoinLifecycle>()) {
            await locator.unregister<PayjoinLifecycle>();
          }
          // Skip cancelling Settings' Drift payjoin-policy stream created inside FakeAsync.
          if (locator.isRegistered<Settings>()) {
            locator.unregister<Settings>(disposingFunction: (_) {});
          }
          await locator.popScope();
          await inv.admission.close();
          await prefsDb?.close();
          await edb.close();
          await labelsDb.close();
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
              database: labelsDb,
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
          arkFundingDatabasePath: '${dir.path}/ark-funding.sqlite',
          initializeArkFunding: true,
          startPayjoinRecovery: false,
          startOrderSwapWatcher: false,
          startAutoswapWatcher: false,
        ),
      );
      expect(setup, isA<Ok<void, Failure>>());

      const session = ExchangeSession(
        environment: ExchangeEnvironment.mainnet,
        epoch: 1,
        sessionId: 'apoc-warn-migrate',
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
        expect(await locator<InputReservationPort>().reservations(), isA<Ok>());
      });

      late String btcId;
      await tester.runAsync(() async {
        final prefs = locator<Preferences>();
        expect(await prefs.setIsSuperuser(true), isA<Ok>());
        expect(await prefs.setIsDevMode(true), isA<Ok>());
        expect(await prefs.setEnvironment(Environment.regtest), isA<Ok>());
        await locator<PostApocalypseFeature>().refresh();

        final secret = (await locator<Secrets>().import(
          words: '${'abandon ' * 11}about'.split(' '),
          language: Language.english,
        ) as Ok<Secret, SecretFailure>).value;
        final xpub = (await secret.derive.xpub(
          network: BitcoinNetwork.regtest,
          scriptType: ScriptType.bip84,
        ) as Ok<String, SecretFailure>).value;
        final desc = (await secret.derive.descriptors.bitcoin(
          network: BitcoinNetwork.regtest,
          scriptType: ScriptType.bip84,
        ) as Ok<({String external, String internal}), SecretFailure>).value;
        btcId = 'wpkh([${secret.id.hex}/84h/1h/0h]):regtest';
        expect(
          await inv.inventory.registerWallet(
            RegisteredWallet(
              id: btcId,
              secretFingerprint: secret.id.hex,
              masterFingerprint: secret.id.hex,
              signer: 'local',
              network: 'bitcoinRegtest',
              xpub: xpub,
              externalDescriptor: desc.external,
              internalDescriptor: desc.internal,
              label: null,
              birthday: null,
              isDefault: true,
            ),
          ),
          isA<Ok>(),
        );
        await locator<ForegroundWalletStartup>().start();
        final firstAddr = (await locator<AddressView>().receiveAddress(
          walletId: btcId,
          advance: true,
        ) as Ok<WalletAddress, AddressViewFailure>).value.address;
        final bdkAddr = bdk.Address(
          address: firstAddr,
          network: bdk.Network.regtest,
        );
        final scriptPubkey = Uint8List.fromList(
          bdkAddr.scriptPubkey().toBytes(),
        );
        bdkAddr.dispose();

        electrumServer = await _LoopbackRegtestElectrum.start(
          scriptPubkey: scriptPubkey,
          amountSat: 10000,
        );
        final port = electrumServer?.port;
        if (port == null) throw StateError('Electrum port unavailable');
        expect(
          await locator<ElectrumDefaultsProvisioner>().prepareForegroundStorage(
            NetworkEnv.regtest,
            regtestProfile: RegtestElectrumProfile.of(
              RegtestProfile.forRegtest(
                host: '127.0.0.1',
                defines: {
                  'BULL_REGTEST_ELECTRUM_BITCOIN': 'tcp://127.0.0.1:$port',
                  'BULL_REGTEST_ELECTRUM_LIQUID': 'tcp://127.0.0.1:$port',
                },
              ),
            ),
          ),
          isA<Ok>(),
        );
        final btcDescriptor = BitcoinWalletDescriptor(
          key: WalletKey(id: btcId, network: BitcoinNetwork.regtest),
          scriptType: ScriptType.bip84,
          origin: '[${secret.id.hex}/84h/1h/0h]',
          externalDescriptor: desc.external,
          internalDescriptor: desc.internal,
        );
        expect(await locator<ElectrumSync>().execute(btcDescriptor), isA<Ok>());
        await locator<OverviewHomeController>().refresh();
        expect(await locator<PostApocalypse>().activate(), isA<Ok>());
        await SharedPreferencesAsync().setBool('apocalypse.on', true);
        await locator<Apocalypse>().refresh();
        priceApi = await FakePriceApi.start();
      });

      expect(locator<Apocalypse>().state.value.active, isTrue);
      expect(locator<Apocalypse>().sendingOff.value, isTrue);
      expect(locator<Apocalypse>().receivingOff.value, isTrue);
      expect(locator<OverviewHomeController>().value.knownBalanceSat, 10000);

      router = AppRouter.router;
      final settingsCubit = _MockSettingsCubit();
      addTearDown(settingsCubit.close);
      whenListen(
        settingsCubit,
        const Stream<SettingsState>.empty(),
        initialState: const SettingsState(),
      );
      await tester.pumpWidget(
        ExchangeSessionScope(
          exchange: () => locator<Exchange>(),
          preferences: () => locator<Preferences>(),
          child: MultiBlocProvider(
            providers: [
              BlocProvider<SettingsCubit>.value(value: settingsCubit),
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
                SwapLocalizations.delegate,
                ReceiveLocalizations.delegate,
                ExchangeLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => child == null
                  ? const SizedBox.shrink()
                  : Settings.amountScope(
                      navigatorKey: AppRouter.rootNavigatorKey,
                      child: child,
                    ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Quantum apocalypse detected'), findsOneWidget);
      expect(find.text('Migrate wallet'), findsOneWidget);

      await tester.tap(find.text('Migrate wallet'));
      final clock = Stopwatch()..start();
      while (find.byType(SwapConfirmView).evaluate().isEmpty &&
          clock.elapsed < const Duration(seconds: 15)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(SwapConfirmView), findsOneWidget);
      expect(find.byType(SwapConfirmView).hitTestable(), findsOneWidget);
      expect(
        find.widgetWithText(BullButton, 'Confirm').hitTestable(),
        findsOneWidget,
      );
      expect(
        find.text('Quantum apocalypse detected').hitTestable(),
        findsNothing,
      );
      expect(find.text('Quantum apocalypse detected'), findsNothing);
    },
  );
}
