import 'dart:io';

import 'package:drift/native.dart';
import 'package:electrum/electrum.dart';
import 'package:electrum/setup.dart';
import 'package:electrum/testing.dart'
    show ElectrumDatabase, createElectrumForTesting;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:secrets/storage.dart' show backgroundSwapKeychain;
import 'package:secrets/testing.dart';
import 'package:swaps/src/data/swap_integrations.dart' show BullSwapsLog;
import 'package:swaps/src/data/models/swap_network.dart';
import 'package:swaps/swaps.dart';

import 'support/real_swap_backends.dart';

class _Keychain extends FakeSecureStoragePlatform {
  final readKeys = <String>[];

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) {
    readKeys.add(key);
    return super.read(key: key, options: options);
  }
}

class _Preferences extends Mock implements Preferences {}

class _Electrum extends Mock implements Electrum {}

class _Servers extends Mock implements ElectrumServers {}

class _Options extends Mock implements ElectrumServerOptions {}

class _Log extends Mock implements SwapsLog {}

class _BudgetRepository extends Mock implements BoltzSwapRepository {}

class _ClaimElectrum extends ReproElectrumBackend {
  int recoveryChecks = 0;

  @override
  Future<bool> usesCustomServers({
    required bool isLiquid,
    required NetworkEnv environment,
  }) async {
    recoveryChecks++;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  SwapModel receive({
    String id = 'R00000000001',
    String status = 'claimable',
    String? receiveAddress = 'bc1qclaim',
    String? receiveTxid,
    bool wasDirectPayment = false,
    NetworkEnv environment = NetworkEnv.mainnet,
  }) => SwapModel.lnReceive(
    id: id,
    type: SwapType.lightningToBitcoin.name,
    status: status,
    network: swapNetworkForType(
      SwapType.lightningToBitcoin,
      environment,
    ).persistenceCode,
    keyIndex: 0,
    creationTime: DateTime.now().millisecondsSinceEpoch,
    receiveWalletId: 'w-btc',
    invoice: environment == NetworkEnv.regtest
        ? 'lnbcrt-invoice'
        : 'lnbc-invoice',
    receiveAddress: receiveAddress,
    receiveTxid: receiveTxid,
    wasDirectPayment: wasDirectPayment,
  );

  group('claim side', () {
    test('a Lightning receive with a stored address and no claim', () {
      expect(BackgroundSwapClaims.claimSide(receive().toEntity()), isTrue);
    });

    test('nothing claimed twice, paid directly or without an address', () {
      for (final model in [
        receive(receiveTxid: 'claim-txid'),
        receive(wasDirectPayment: true),
        receive(receiveAddress: null),
      ]) {
        expect(BackgroundSwapClaims.claimSide(model.toEntity()), isFalse);
      }
    });

    test('an onion Boltz server is never reached without Tor', () {
      expect(
        BackgroundSwapClaims.isOnionHost('http://boltzabc.onion/api'),
        isTrue,
      );
      expect(
        BackgroundSwapClaims.isOnionHost('https://api.boltz.exchange'),
        isFalse,
      );
    });
  });

  group('open', () {
    const settings = SettingsEntity(
      environment: Environment.mainnet,
      bitcoinUnit: BitcoinUnit.sats,
      currencyCode: 'USD',
    );
    const networks = [
      ElectrumServerNetwork.bitcoinMainnet,
      ElectrumServerNetwork.liquidMainnet,
    ];
    const skipped = Ok<BackgroundSwapClaims?, SwapsFailure>(null);
    final retry = isA<Err<BackgroundSwapClaims?, SwapsFailure>>();

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      final previous = swapsLog;
      addTearDown(() => swapsLog = previous);
    });

    Future<Result<BackgroundSwapClaims?, SwapsFailure>> open({
      Result<SettingsEntity, PreferencesFailure> preferencesResult = const Ok(
        settings,
      ),
      ElectrumServerNetwork? onion,
      ElectrumServerNetwork? socks5,
      ElectrumServerNetwork? unreadableServers,
      ElectrumServerNetwork? unreadableOptions,
      bool mayOpenElectrum = true,
      Electrum? configuredElectrum,
      Future<BoltzSwapsDatabase?> Function()? openDatabase,
      RegtestProfile? Function()? resolveProfile,
    }) {
      final preferences = _Preferences();
      when(preferences.fetch).thenAnswer((_) async => preferencesResult);
      final electrum = _Electrum();
      final servers = _Servers();
      final options = _Options();
      when(() => electrum.servers).thenReturn(servers);
      when(() => servers.options).thenReturn(options);
      for (final network in networks) {
        when(() => servers.hasActiveOnionServer(network: network)).thenAnswer(
          (_) async => network == unreadableServers
              ? const Err(ElectrumLoadFailure())
              : Ok(network == onion),
        );
        when(() => options.fetch(network: network)).thenAnswer(
          (_) async => network == unreadableOptions
              ? const Err(ElectrumLoadFailure())
              : Ok(
                  ElectrumOptions(
                    stopGap: 20,
                    timeout: 5,
                    retry: 5,
                    validateDomain: true,
                    network: network,
                    socks5: network == socks5 ? '127.0.0.1:9050' : null,
                  ),
                ),
        );
      }
      return BackgroundSwapClaims.open(
        openDatabase:
            openDatabase ??
            () async => fail('A refused run must not open swaps'),
        keychain: ReproKeychainBackend().capability,
        preferences: preferences,
        openElectrum: () async => mayOpenElectrum
            ? configuredElectrum ?? electrum
            : fail('A refused run must not open Electrum'),
        regtestProfileResolver:
            resolveProfile ?? RegtestProfile.fromBuildEnvironment,
      );
    }

    test('an explicit Tor proxy is skipped before opening Electrum', () async {
      expect(
        await open(
          preferencesResult: Ok(settings.copyWith(useTorProxy: true)),
          mayOpenElectrum: false,
        ),
        skipped,
      );
    });

    test('unreadable preferences retry before opening Electrum', () async {
      expect(
        await open(
          preferencesResult: const Err(PreferencesReadFailure()),
          mayOpenElectrum: false,
        ),
        retry,
      );
    });

    for (final network in networks) {
      test('an active ${network.name} onion is skipped', () async {
        expect(await open(onion: network), skipped);
      });

      test('a ${network.name} SOCKS5 route is skipped', () async {
        expect(await open(socks5: network), skipped);
      });

      test('unreadable ${network.name} servers or options retry', () async {
        expect(await open(unreadableServers: network), retry);
        expect(await open(unreadableOptions: network), retry);
      });
    }

    test(
      'regtest without a profile is refused before opening Electrum',
      () async {
        expect(
          await open(
            preferencesResult: Ok(
              settings.copyWith(environment: Environment.regtest),
            ),
            mayOpenElectrum: false,
            resolveProfile: () => null,
          ),
          isA<Err<BackgroundSwapClaims?, SwapsFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<SwapsUnsupportedNetworkFailure>(),
          ),
        );
      },
    );

    test(
      'a due regtest claim is processed against the configured Boltz API',
      () async {
        final overrides = HttpOverrides.current;
        HttpOverrides.global = null;
        addTearDown(() => HttpOverrides.global = overrides);
        final requestedPaths = <String>[];
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((request) {
          requestedPaths.add(request.uri.path);
          request.response
            ..statusCode = HttpStatus.notFound
            ..close();
        });
        final db = BoltzSwapsDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final storage = SwapStorage(
          rows: DriftSwapRowStore(db),
          secrets: ReproKeychainBackend().capability,
        );
        final swap = receive(environment: NetworkEnv.regtest);
        await storage.store(swap);
        final profile = RegtestProfile.forRegtest(
          host: '127.0.0.1',
          defines: {
            'BULL_REGTEST_BOLTZ_API': 'http://127.0.0.1:${server.port}/v2',
          },
        );
        final electrumDb = ElectrumDatabase(NativeDatabase.memory());
        addTearDown(electrumDb.close);
        final electrum = createElectrumForTesting(
          database: electrumDb,
          readPreferences: () async => const Ok((
            isSuperuser: true,
            isDevModeEnabled: true,
            useTorProxy: false,
            torProxyPort: 9050,
          )),
          tor: null,
        );
        expect(
          await electrum.foregroundStorage.prepareForegroundStorage(
            NetworkEnv.regtest,
            regtestProfile: RegtestElectrumProfile.of(profile),
          ),
          isA<Ok<void, ElectrumFailure>>(),
        );

        final result = await open(
          preferencesResult: Ok(
            settings.copyWith(environment: Environment.regtest),
          ),
          openDatabase: () async => db,
          configuredElectrum: electrum,
          resolveProfile: () => profile,
        );
        final claims = switch (result) {
          Ok(value: final claims?) => claims,
          _ => fail('Expected a headless regtest claim runner, got $result'),
        };
        addTearDown(claims.close);

        expect(
          await claims.run(remaining: () => const Duration(seconds: 40)),
          BackgroundSwapClaimsOutcome.retry,
        );
        expect(requestedPaths, ['/v2/swap/${swap.id}']);
      },
    );

    test('an unreadable server choice is retried, not replaced by the '
        'default server', () async {
      SharedPreferences.setMockInitialValues({'swaps.boltz.url': 'not a host'});

      expect(await open(), isA<Err<BackgroundSwapClaims?, SwapsFailure>>());
    });

    test('an onion server choice is skipped', () async {
      SharedPreferences.setMockInitialValues({
        'swaps.boltz.url': 'boltzabc.onion',
      });

      expect(switch (await open()) {
        Ok(:final value) => value,
        Err() => fail('An onion server is skipped, not failed'),
      }, isNull);
    });

    test('background open installs the application logger', () async {
      swapsLog = _Log();
      SharedPreferences.setMockInitialValues({
        'swaps.boltz.url': 'boltzabc.onion',
      });

      expect(await open(), const Ok<BackgroundSwapClaims?, SwapsFailure>(null));
      expect(swapsLog, isA<BullSwapsLog>());
    });
  });

  group('run', () {
    late BoltzSwapsDatabase db;
    late SwapStorage storage;
    late _Keychain keychain;
    late BackgroundSwapClaims claims;
    late _ClaimElectrum electrum;
    late HttpServer boltzServer;
    late int boltzRequests;

    setUp(() async {
      // The test binding fakes every HTTP request; this group counts the
      // real ones reaching a local Boltz stand-in.
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = overrides);
      boltzRequests = 0;
      boltzServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      boltzServer.listen((request) {
        boltzRequests++;
        request.response
          ..statusCode = HttpStatus.notFound
          ..close();
      });
      db = BoltzSwapsDatabase(NativeDatabase.memory());
      keychain = _Keychain()..install();
      keychain.entries['swap_master_key_mainnet'] = 'never-read';
      storage = SwapStorage(
        rows: DriftSwapRowStore(db),
        secrets: backgroundSwapKeychain(),
      );
      electrum = _ClaimElectrum();
      final boltz = BoltzSwapRepository.connect(
        url: 'http://127.0.0.1:${boltzServer.port}',
        storage: storage,
        environment: NetworkEnv.mainnet,
        electrum: electrum,
        lockupChain: ReproChainBackend(),
        newAddressFor: (_) async =>
            throw StateError('A background claim asks no wallet'),
        walletTx: null,
        walletTxs: (_, {bool sync = false}) async => null,
        fastestFee: ({
          required txSize,
          required isLiquid,
          required environment,
        }) async => 1,
        wallets: ({required environment}) async => const [],
        swapMasterKeySource: ({required environment}) async => null,
      );
      claims = BackgroundSwapClaims.over(
        boltz,
        SwapStoreImpl(storage: storage, environment: NetworkEnv.mainnet),
      );
      addTearDown(() async {
        await claims.close();
        await db.close();
        await boltzServer.close(force: true);
      });
    });

    test('nothing due is done', () async {
      await storage.store(receive(receiveTxid: 'claim-txid'));

      expect(
        await claims.run(remaining: () => const Duration(seconds: 40)),
        BackgroundSwapClaimsOutcome.done,
      );
    });

    test('a claim that cannot complete is retried, reading only its own '
        'swap secret', () async {
      await storage.store(receive());

      expect(
        await claims.run(remaining: () => const Duration(seconds: 40)),
        BackgroundSwapClaimsOutcome.retry,
      );
      expect(keychain.readKeys, isNotEmpty);
      expect(
        keychain.readKeys.where((key) => key.contains('master_key')),
        isEmpty,
      );
      expect(electrum.recoveryChecks, 0);
    });

    test(
      'a legacy swap blob that needs migration is left to the app',
      () async {
        final swap = receive();
        await storage.store(swap);
        final legacyKey = 'swap_${swap.id}';
        keychain.entries[legacyKey] = 'legacy-blob';

        expect(
          await claims.run(remaining: () => const Duration(seconds: 40)),
          BackgroundSwapClaimsOutcome.done,
        );
        expect(keychain.readKeys, contains(legacyKey));
        expect(keychain.entries[legacyKey], 'legacy-blob');
      },
    );

    test('a run out of time is retried before reaching Boltz', () async {
      await storage.store(receive());

      expect(
        await claims.run(remaining: () => Duration.zero),
        BackgroundSwapClaimsOutcome.retry,
      );
      expect(boltzRequests, 0);
      expect(keychain.readKeys, isEmpty);
    });

    test('9.999 seconds is not enough to admit a claim', () async {
      await storage.store(receive());
      const remaining = Duration(milliseconds: 9999);

      expect(
        await claims.run(remaining: () => remaining),
        BackgroundSwapClaimsOutcome.retry,
      );
      expect(boltzRequests, 0);
      expect(keychain.readKeys, isEmpty);
    });
  });

  group('budget', () {
    late SwapStorage storage;
    late _BudgetRepository repository;
    late BackgroundSwapClaims claims;
    late Duration budget;
    late Duration elapsed;
    late Duration readCost;
    late Duration claimCost;
    late List<Duration> timeouts;
    late List<String> admitted;

    setUpAll(() {
      registerFallbackValue(receive().toEntity());
      registerFallbackValue(Duration.zero);
    });
    setUp(() {
      final db = BoltzSwapsDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      storage = SwapStorage(
        rows: DriftSwapRowStore(db),
        secrets: ReproKeychainBackend().capability,
      );
      repository = _BudgetRepository();
      claims = BackgroundSwapClaims.over(
        repository,
        SwapStoreImpl(storage: storage, environment: NetworkEnv.mainnet),
      );
      budget = const Duration(seconds: 16);
      elapsed = readCost = claimCost = Duration.zero;
      timeouts = [];
      admitted = [];
      when(
        () => repository.reconcileSwaps(any(), timeout: any(named: 'timeout')),
      ).thenAnswer((call) async {
        timeouts.add(call.namedArguments[#timeout] as Duration);
      });
      when(() => repository.getSwap(swapId: any(named: 'swapId')))
          .thenAnswer((call) async {
            elapsed += readCost;
            final id = call.namedArguments[#swapId] as String;
            final model = await storage.fetch(BitcoinNetwork.mainnet, id);
            if (model == null) fail('Missing local swap $id');
            return model.toEntity();
          });
      when(() => repository.claim(any())).thenAnswer((call) async {
        final swap = call.positionalArguments.single as Swap;
        admitted.add(swap.id);
        elapsed += claimCost;
        return const Ok('claim-txid');
      });
    });

    Future<BackgroundSwapClaimsOutcome> run() =>
        claims.run(remaining: () => budget - elapsed);

    test('16 seconds leaves 6 seconds for reconciliation', () async {
      await storage.store(receive());

      expect(await run(), BackgroundSwapClaimsOutcome.done);
      expect(timeouts, [const Duration(seconds: 6)]);
      expect(admitted, hasLength(1));
    });

    test('background reconciliation is capped at 30 seconds', () async {
      budget = const Duration(minutes: 1);
      await storage.store(receive());

      expect(await run(), BackgroundSwapClaimsOutcome.done);
      expect(timeouts, [const Duration(seconds: 30)]);
    });

    test('rechecks the reserve after reading the current swap', () async {
      readCost = const Duration(milliseconds: 6001);
      await storage.store(receive());

      expect(await run(), BackgroundSwapClaimsOutcome.retry);
      expect(timeouts, [const Duration(seconds: 6)]);
      expect(admitted, isEmpty);
    });

    test(
      'exactly 10 seconds admits a local claim without reconciliation',
      () async {
        budget = const Duration(seconds: 10);
        await storage.store(receive());

        expect(await run(), BackgroundSwapClaimsOutcome.done);
        expect(timeouts, isEmpty);
        expect(admitted, hasLength(1));
      },
    );

    test(
      'a pending local candidate retries when reconciliation was skipped',
      () async {
        budget = const Duration(seconds: 10);
        await storage.store(receive(status: 'pending'));

        expect(await run(), BackgroundSwapClaimsOutcome.retry);
        expect(timeouts, isEmpty);
        expect(admitted, isEmpty);
      },
    );

    test(
      'the second claim is refused after the first spends the reserve',
      () async {
        claimCost = const Duration(seconds: 7);
        await storage.store(receive());
        await storage.store(receive(id: 'R00000000002'));

        expect(await run(), BackgroundSwapClaimsOutcome.retry);
        expect(admitted, hasLength(1));
      },
    );
  });
}
