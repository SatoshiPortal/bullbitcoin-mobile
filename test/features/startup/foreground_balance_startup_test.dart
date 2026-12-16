import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:access/setup.dart';
import 'package:access/testing.dart';
import 'package:bb_mobile/app.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegate;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:preferences/testing.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:secrets/storage.dart';
import 'package:startup/startup.dart';
import 'package:startup/testing.dart';
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart';

import '../../../packages/secrets/test/support/open_inventory.dart';
import '../../../packages/sync/test/support/connections.dart';
import '../../../packages/sync/test/support/liquid_electrum_fixture.dart';
import '../../../packages/sync/test/support/regtest_wallet.dart'
    show regtestDescriptor;
import '../../../packages/sync/test/support/startup_wallet_stores.dart';
import '../../support/preferences_database.dart';

final class _StartupBloc extends Mock implements AppStartupBloc {}

/// Counts entry to the port even when it refuses before calling the worker.
final class _StartupConnections implements WalletConnectionPort {
  final runs = <Network>[];
  WalletConnectionPort? later;

  @override
  Future<Result<T, SyncFailure>> run<T>({
    required Network network,
    required Future<Result<T, SyncFailure>> Function(WalletConnection)
    operation,
    required bool Function(SyncFailure) mayRetry,
  }) {
    runs.add(network);
    return later?.run(
          network: network,
          operation: operation,
          mayRetry: mayRetry,
        ) ??
        Future.value(const Err(SyncConnectionFailure()));
  }
}

/// A passive publication source for one wallet generation.
final class _Balances {
  final _listeners = <StreamController<WalletSnapshot?>>[];
  WalletSnapshot? _value;
  var listens = 0;
  var cancels = 0;

  WalletSnapshot? get now => _value;

  Stream<WalletSnapshot?> get stream {
    late final StreamController<WalletSnapshot?> controller;
    controller = StreamController<WalletSnapshot?>(
      onListen: () {
        listens++;
        _listeners.add(controller);
        controller.add(now);
      },
      onCancel: () {
        cancels++;
        _listeners.remove(controller);
      },
    );
    return controller.stream;
  }

  void publish(WalletSnapshot? value) {
    _value = value;
    for (final controller in _listeners.toList()) {
      controller.add(value);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BullSdk.init);
  tearDownAll(BullSdk.dispose);
  late Directory directory;
  late SecretsInventory inventory;
  late Sync native;
  late ForegroundBalanceStartup balances;
  late ForegroundWalletStartup startup;
  late Completer<Result<void, SyncFailure>> initializing;
  late StreamController<bool> transitions;
  late StreamController<WalletRevisionState> revisions;
  late List<WalletCatalogueStamp> selections;
  late Map<WalletKey, _Balances> values;
  late Map<WalletKey, int> generations;
  late List<
    ({WalletKey key, WalletCatalogueStamp catalogue, WalletRevision revision})
  >
  loads;
  late Future<void> Function(WalletKey key)? beforeLoad;
  late Future<void> Function()? beforeSelection;
  late SyncFailure? nextOpenFailure;
  late Map<WalletKey, SyncFailure> loadFailures;
  late NetworkEnv? network;
  late bool changing;
  late int initializations;
  late int started;
  late int opens;
  late bool allowNativeOpen;
  late int nativeOpens;
  late int probeMicros;
  final btc = WalletKey(id: 'btc', network: BitcoinNetwork.regtest);
  final liquid = WalletKey(id: 'liquid', network: LiquidNetwork.regtest);
  final testnet = WalletKey(id: 'btc', network: BitcoinNetwork.testnet);
  final outside = WalletKey(id: 'outside', network: BitcoinNetwork.regtest);

  WalletRevision stamp(WalletKey key, [int revision = 1]) =>
      testRevision(key: key, generation: 1, revision: revision);

  WalletSnapshot published(WalletKey key, int total) {
    final data = Balances(
      confirmedSat: BigInt.from(total),
      immatureSat: BigInt.zero,
      trustedPendingSat: BigInt.zero,
      untrustedPendingSat: BigInt.zero,
      spendableSat: BigInt.from(total),
      totalSat: BigInt.from(total),
    );
    return testBalanceSnapshot(data);
  }

  Future<void> until(bool Function() ready) async {
    for (var i = 0; i < 300 && !ready(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(ready(), isTrue);
  }

  /// The shared balances the harness opened for [key]. A missing entry is a
  /// setup mistake, reported with the key rather than a bare null error.
  _Balances balancesOf(WalletKey key) {
    final balances = values[key];
    if (balances == null) {
      throw StateError('No shared balances opened for ${key.id}');
    }
    return balances;
  }

  Future<Result<ForegroundBalanceHandle, SyncFailure>> openWallet(
    WalletKey key,
  ) async {
    opens++;
    if (nextOpenFailure case final failure?) {
      nextOpenFailure = null;
      return Err(failure);
    }
    final generation = generations[key] ?? 1;
    final revision = testRevision(
      key: key,
      generation: generation,
      revision: 1,
    );
    final balances = values.putIfAbsent(key, _Balances.new);
    return Ok((
      snapshot: () => balances.now,
      snapshots: balances.stream,
      revision: revision,
      load: (catalogue) async {
        loads.add((key: key, catalogue: catalogue, revision: revision));
        await beforeLoad?.call(key);
        if (loadFailures.remove(key) case final failure?) return Err(failure);
        return Ok(revision);
      },
    ));
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('balance-startup-');
    final fixture = await openFreshInventory(directory);
    inventory = fixture.inventory;
    transitions = StreamController<bool>.broadcast(sync: true);
    revisions = StreamController<WalletRevisionState>.broadcast(sync: true);
    selections = [];
    values = {};
    generations = {};
    loads = [];
    beforeLoad = null;
    beforeSelection = null;
    nextOpenFailure = null;
    loadFailures = {};
    changing = false;
    network = NetworkEnv.regtest;
    initializations = 0;
    started = 0;
    opens = 0;
    allowNativeOpen = false;
    nativeOpens = 0;
    probeMicros = 0;
    BalanceStartupProbe.reset();
    initializing = Completer<Result<void, SyncFailure>>();
    final connections = FixtureConnections([]);
    native = openSync(
      catalog: SecretsWalletCatalog.foreground(inventory),
      reserved: const NoReservedAddresses(),
      inputReservations: NoInputReservations(),
      deleteCatalogEntry: (_) => throw StateError('Unexpected delete'),
      electrum: ElectrumSync(
        connections: connections,
        documentsDirectory: () => throw StateError('Unexpected sync'),
        readRevision: (_) => throw StateError('Unexpected sync'),
      ),
      documentsDirectory: () async {
        if (!allowNativeOpen) throw StateError('Unexpected runtime open');
        return '${directory.path}/native';
      },
      freezes: MemoryFreezeStore(),
      connections: connections,
      onStoresOpened: (_) => nativeOpens++,
    );
    balances = ForegroundBalanceStartup.testing(
      catalogue: inventory.walletCatalogue,
      session: inventory.foregroundSession,
      transitions: transitions.stream,
      environmentChanging: () => changing,
      isUnprotected: () async =>
          (await inventory.isProtected()).fold((value) => !value, (_) => false),
      readEnvironment: () async => network,
      select: (catalogue) async {
        selections.add(catalogue);
        await beforeSelection?.call();
        return Ok([btc, liquid, testnet]);
      },
      open: openWallet,
      revisions: () => revisions.stream,
      probe: BalanceStartupProbe(
        monotonicMicros: () => probeMicros,
        residentBytes: () => 1000,
      ),
    );
    startup = ForegroundWalletStartup(
      initialize: () {
        initializations++;
        return initializing.future;
      },
      startWatchers: () => started++,
      balances: balances,
    );
    addTearDown(() async {
      await startup.dispose();
      valueOf(await native.close());
      await transitions.close();
      await revisions.close();
      await inventory.close();
      await fixture.admission.close();
      await directory.delete(recursive: true);
    });
  });

  final startupTimeout = const Duration(seconds: 8);

  Future<BitcoinWalletDescriptor> registerStartupBitcoin() async {
    final vector = regtestDescriptor();
    final key = WalletKey(
      id: '${vector.origin}:regtest',
      network: BitcoinNetwork.regtest,
    );
    valueOf(
      await inventory.registerWallet(
        watchOnlyWallet(
          key.id,
          network: 'bitcoinRegtest',
          external: vector.externalDescriptor,
          internal: vector.internalDescriptor,
        ),
      ),
    );
    return BitcoinWalletDescriptor(
      key: key,
      scriptType: vector.scriptType,
      origin: vector.origin,
      externalDescriptor: vector.externalDescriptor,
      internalDescriptor: vector.internalDescriptor,
    );
  }

  Future<ForegroundBalanceStartup> mountProduction({
    Future<Result<ForegroundBalanceHandle, SyncFailure>> Function(WalletKey)?
    open,
  }) async {
    final database = await createPreferencesDatabase();
    final preferences = PreferencesTesting.fromDao(PreferencesDao(database));
    addTearDown(database.close);
    addTearDown(preferences.close);
    valueOf(await preferences.setIsSuperuser(true));
    valueOf(await preferences.setIsDevMode(true));
    valueOf(await preferences.setEnvironment(Environment.regtest));
    return ForegroundBalanceStartup.mount(
      runtime: () => native,
      inventory: inventory,
      preferences: preferences,
      open: open,
    );
  }

  ElectrumSync reopenNative(
    _StartupConnections connections, {
    void Function(ForegroundStores)? onOpen,
  }) {
    late ForegroundStores stores;
    final engine = ElectrumSync(
      connections: connections,
      documentsDirectory: () async => '${directory.path}/native',
      readRevision: (key) => stores.revisions.read(key),
    );
    native = openSync(
      catalog: SecretsWalletCatalog.foreground(inventory),
      reserved: const NoReservedAddresses(),
      inputReservations: NoInputReservations(),
      deleteCatalogEntry: (_) => fail('Unexpected delete'),
      electrum: engine,
      documentsDirectory: () async => '${directory.path}/native',
      freezes: MemoryFreezeStore(),
      connections: connections,
      onStoresOpened: (opened) {
        stores = opened;
        onOpen?.call(opened);
      },
    );
    return engine;
  }

  Future<void> waitForBalance(
    ForegroundBalanceStartup balances,
    WalletKey key,
    BigInt expected,
  ) async {
    final observation = balances.observation;
    bool ready() {
      final context = observation.current;
      return context != null && observation.balance(context, key) == expected;
    }

    if (!ready()) {
      await observation.changes
          .firstWhere((_) => ready())
          .timeout(startupTimeout);
    }
  }

  test(
    'unlock restores funded Bitcoin offline while Liquid waits for catch-up',
    () async {
      allowNativeOpen = true;
      final bitcoin = await registerStartupBitcoin();
      final liquid = WalletKey(
        id: 'elwpkh([73c5da0a/84h/1h/0h]):regtest',
        network: LiquidNetwork.regtest,
      );
      final vector = jsonDecode(
        await File('packages/sync/test/fixtures/retained_liquid_deposit.json')
            .readAsString(),
      ) as Map<String, dynamic>;
      valueOf(
        await inventory.registerWallet(
          watchOnlyWallet(
            liquid.id,
            network: 'liquidRegtest',
            external: vector['descriptor'] as String,
          ),
        ),
      );
      valueOf(await native.initialize());
      valueOf(await native.receive(bitcoin.key));
      final issued = valueOf(await native.receive(liquid, advance: true)).index;
      valueOf(await native.close());
      final root = '${directory.path}/native';
      final stamp = fundStoredBitcoin(root, bitcoin);
      // Replay the first encrypted update twice. Its previous wallet status
      // only matches the empty cache, so the second replay requires LWK repair.
      final first = File(
        '${nativeWalletStoragePath(root, liquid)}/${vector['path']}',
      );
      await first.writeAsBytes(base64Decode(vector['update'] as String));
      await first.copy(
        first.path.replaceFirst(RegExp(r'000000000000$'), '000000000001'),
      );

      final connections = _StartupConnections();
      final engine = reopenNative(connections);
      final mountedBalances = await mountProduction();
      final mounted = ForegroundWalletStartup(
        initialize: native.initialize,
        startWatchers: () {},
        balances: mountedBalances,
      );
      addTearDown(mounted.dispose);
      await mounted.start();
      expect(connections.runs, isEmpty, reason: 'initialization is local only');
      final observation = mountedBalances.observation;
      await waitForBalance(mountedBalances, bitcoin.key, BigInt.from(54321));
      final context = observation.current ?? fail('Missing startup context');
      expect(observation.balance(context, liquid), isNull);
      final btcWallet = valueOf(await native.wallet(bitcoin.key));
      expect(btcWallet.snapshot, isNotNull);
      expect(btcWallet.snapshot?.history, hasLength(1));
      expect(valueOf(await native.readRevision(bitcoin.key)).stamp, stamp);
      final liquidWallet = valueOf(await native.wallet(liquid));
      expect(
        await liquidWallet.load(),
        isA<Err<WalletRevision, SyncFailure>>().having(
          (error) => error.failure,
          'failure',
          isA<SyncNeedsRepairFailure>(),
        ),
      );
      expect(liquidWallet.snapshot, isNull);
      expect(storedStartupReadiness(root, liquid), (
        needsSync: true,
        issued: issued,
      ));
      expect(
        connections.runs,
        isEmpty,
        reason: 'local loads never enter the worker',
      );

      // This route doesn't exist during startup. The explicit foreground pass
      // uses only a synthetic loopback Electrum server, not a live endpoint.
      final fixture = await LiquidElectrumFixture.start();
      addTearDown(fixture.close);
      connections.later = fixture;
      final catalogue = SecretsWalletCatalog.foreground(inventory);
      valueOf(
        await ForegroundWalletSynchronization(
          engine,
          native: native,
        ).executeKey(liquid, catalogue),
      );
      await waitForBalance(mountedBalances, liquid, BigInt.zero);
      expect(storedStartupReadiness(root, liquid), (
        needsSync: false,
        issued: issued,
      ));
      expect(connections.runs, [LiquidNetwork.regtest]);
      expect(fixture.histories, hasLength(1));
    },
  );

  test(
    'startup observes a same-stamp writer release after provisioning Busy',
    () async {
      allowNativeOpen = true;
      final bitcoin = await registerStartupBitcoin();
      valueOf(await native.initialize());
      valueOf(await native.receive(bitcoin.key));
      valueOf(await native.close());
      final stamp = fundStoredBitcoin('${directory.path}/native', bitcoin);
      final connections = _StartupConnections();
      final writer = HeldStartupWriter();
      late Future<Result<WalletRevision, SyncFailure>> writing;
      reopenNative(
        connections,
        onOpen: (stores) {
          writing = writer.hold(
            stores,
            SecretsWalletCatalog.foreground(inventory),
            stamp,
          );
        },
      );
      final attempted = Completer<void>();
      final mountedBalances = await mountProduction(
        open: (key) async {
          switch (await native.wallet(key)) {
            case Err(:final failure):
              if (!attempted.isCompleted) attempted.complete();
              return Err(failure);
            case Ok(:final value):
              return Ok((
                snapshot: () => value.snapshot,
                snapshots: value.snapshots,
                revision: value.revision,
                load: (catalogue) async {
                  final result = await native.loadWalletFromCatalogue(
                    value,
                    catalogue,
                  );
                  if (!attempted.isCompleted) attempted.complete();
                  return result;
                },
              ));
          }
        },
      );
      final mounted = ForegroundWalletStartup(
        initialize: native.initialize,
        startWatchers: () {},
        balances: mountedBalances,
      );
      addTearDown(mounted.dispose);
      final starting = mounted.start();
      try {
        await writer.entered.future.timeout(startupTimeout);
        await starting.timeout(startupTimeout);
        await attempted.future.timeout(startupTimeout);
        final observation = mountedBalances.observation;
        final context = observation.current ?? fail('Missing startup context');
        expect(observation.balance(context, bitcoin.key), isNull);
      } finally {
        writer.release.complete();
        expect(valueOf(await writing), stamp);
      }
      await waitForBalance(mountedBalances, bitcoin.key, BigInt.from(54321));
      expect(connections.runs, isEmpty);
    },
  );

  test(
    'production mount retains both cold native balances off shell',
    () async {
      allowNativeOpen = true;
      final vector = regtestDescriptor();
      final key = WalletKey(
        id: '${vector.origin}:regtest',
        network: BitcoinNetwork.regtest,
      );
      final liquidKey = WalletKey(
        id: 'elwpkh([73c5da0a/84h/1h/0h]):regtest',
        network: LiquidNetwork.regtest,
      );
      final vectorJson = jsonDecode(
        await File('packages/sync/test/fixtures/retained_liquid_deposit.json')
            .readAsString(),
      ) as Map<String, dynamic>;
      valueOf(
        await inventory.registerWallet(
          watchOnlyWallet(
            key.id,
            network: 'bitcoinRegtest',
            external: vector.externalDescriptor,
            internal: vector.internalDescriptor,
          ),
        ),
      );
      valueOf(
        await inventory.registerWallet(
          watchOnlyWallet(
            liquidKey.id,
            network: 'liquidRegtest',
            external: vectorJson['descriptor'] as String,
          ),
        ),
      );
      final database = await createPreferencesDatabase();
      final preferences = PreferencesTesting.fromDao(PreferencesDao(database));
      addTearDown(database.close);
      addTearDown(preferences.close);
      valueOf(await preferences.setIsSuperuser(true));
      valueOf(await preferences.setIsDevMode(true));
      valueOf(await preferences.setEnvironment(Environment.regtest));
      final mountedBalances = ForegroundBalanceStartup.mount(
        runtime: () => native,
        inventory: inventory,
        preferences: preferences,
      );
      final mounted = ForegroundWalletStartup(
        initialize: native.initialize,
        startWatchers: () => started++,
        balances: mountedBalances,
      );
      addTearDown(mounted.dispose);
      final observation = mountedBalances.observation;
      await mounted.start();
      await until(() {
        final context = observation.current;
        return context != null &&
            observation.balance(context, key) != null &&
            observation.balance(context, liquidKey) != null;
      });
      expect(started, 1);
      final context = observation.current;
      if (context == null) throw StateError('Expected an admitted catalogue');
      expect(observation.balance(context, key), BigInt.zero);
      expect(observation.balance(context, liquidKey), BigInt.zero);
      expect(nativeOpens, 1);
    },
  );

  test(
    'no-PIN startup returns while its one admitted selection waits',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      beforeSelection = () async {
        entered.complete();
        await release.future;
      };
      final shell = startup.start();
      expect(startup.start(), same(shell));
      expect(loads, isEmpty);
      initializing.complete(const Ok(null));
      try {
        await shell;
        await entered.future;
        expect(started, 1);
        expect(initializations, 1);
        expect(loads, isEmpty);
        expect(opens, 0);
      } finally {
        beforeSelection = null;
        release.complete();
      }
      await pumpEventQueue();
      expect(loads.map((value) => value.key), [btc, liquid]);
    },
  );

  test('initialization failure leaves the observation closed but the shell advances', () async {
    final shell = startup.start();
    initializing.complete(const Err(SyncStorageFailure()));
    await shell;
    startup.confirmUnlock();
    changing = true;
    transitions.add(true);
    changing = false;
    transitions.add(false);
    await pumpEventQueue();
    expect(started, 1);
    expect(initializations, 1);
    expect(selections, isEmpty);
    expect(loads, isEmpty);
    expect(opens, 0);
  });

  test(
    'a subscription precedes the first load and no publication is missed',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      beforeLoad = (key) async {
        if (key != btc) return;
        balancesOf(btc).publish(published(btc, 100));
        entered.complete();
        await release.future;
      };
      initializing.complete(const Ok(null));
      await startup.start();
      await entered.future;
      // The first load has not returned, yet its publication was observed: the
      // subscription exists before the load starts. The other wallet may
      // already be open and loading; this test only pins Bitcoin's ordering.
      expect(loads.first.key, btc);
      expect(loads.where((value) => value.key == btc), hasLength(1));
      expect(balancesOf(btc).listens, 1);
      final observation = balances.observation;
      final context = observation.current;
      if (context == null) throw StateError('Expected an admitted catalogue');
      expect(observation.balance(context, btc), BigInt.from(100));
      beforeLoad = null;
      release.complete();
      await until(() => loads.length == 2);
      await pumpEventQueue();
      expect(observation.balance(context, btc), BigInt.from(100));
      expect(loads.map((value) => value.key), unorderedEquals([btc, liquid]));
    },
  );

  test('a held wallet load never serializes the other wallet', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    beforeLoad = (key) async {
      if (key != btc) return;
      entered.complete();
      await release.future;
    };
    initializing.complete(const Ok(null));
    await startup.start();
    await entered.future;
    final observation = balances.observation;
    final context = observation.current;
    if (context == null) throw StateError('Expected an admitted catalogue');
    // Hold Bitcoin's load, then let Liquid open, subscribe and load on its own.
    await until(() => loads.any((value) => value.key == liquid));
    expect(loads.where((value) => value.key == btc), hasLength(1));
    expect(loads.where((value) => value.key == liquid), hasLength(1));
    expect(balancesOf(liquid).listens, 1);
    balancesOf(liquid).publish(published(liquid, 21));
    await pumpEventQueue();
    expect(observation.balance(context, liquid), BigInt.from(21));
    // Bitcoin has still published nothing: releasing Liquid completed only
    // Liquid, and a held Bitcoin load never reads as zero.
    expect(observation.balance(context, btc), isNull);

    // A publish while Bitcoin's own load is in flight never starts a second
    // concurrent task for the same key.
    balancesOf(btc).publish(published(btc, 7));
    await pumpEventQueue();
    expect(loads.where((value) => value.key == btc), hasLength(1));

    beforeLoad = null;
    release.complete();
    await until(
      () => balances.observation.balance(context, btc) == BigInt.from(7),
    );
    await pumpEventQueue();
    expect(loads.where((value) => value.key == btc), hasLength(1));
    expect(loads.where((value) => value.key == liquid), hasLength(1));
  });

  test(
    'a published frame keeps the observation current without another load',
    () async {
      initializing.complete(const Ok(null));
      await startup.start();
      await until(() => loads.length == 2);
      await pumpEventQueue();
      final observation = balances.observation;
      final context = observation.current;
      if (context == null) throw StateError('Expected an admitted catalogue');
      expect(observation.balance(context, btc), isNull);
      expect(BalanceStartupProbe.response()['attempted'], 2);
      expect(BalanceStartupProbe.response()['bitcoinReadyMs'], isNull);
      expect(opens, 2);

      var changes = 0;
      final subscription = observation.changes.listen((_) => changes++);
      addTearDown(subscription.cancel);
      await pumpEventQueue();

      probeMicros = 25 * 1000;
      balancesOf(btc).publish(published(btc, 54321));
      await pumpEventQueue();
      expect(changes, 1);
      expect(observation.balance(context, btc), BigInt.from(54321));
      expect(loads, hasLength(2));
      expect(BalanceStartupProbe.response()['bitcoinReadyMs'], 25);
      expect(BalanceStartupProbe.response()['retained'], 1);
    },
  );

  test(
    'a failed load keeps no value and is not retried at the same revision',
    () async {
      loadFailures[btc] = const SyncStorageFailure();
      initializing.complete(const Ok(null));
      await startup.start();
      await until(() => loads.length == 2);
      final observation = balances.observation;
      final context = observation.current;
      if (context == null) throw StateError('Expected an admitted catalogue');
      // The other wallet loaded normally; the failed one never became a zero.
      expect(loads.where((value) => value.key == btc), hasLength(1));
      expect(observation.balance(context, btc), isNull);
      expect(observation.isCurrent(context), isTrue);

      // Nothing restarts the failed load on its own: no retry loop, and a
      // same-stamp revision event does not reset the wallet.
      await pumpEventQueue();
      revisions.add(
        WalletRevisionState(
          stamp: stamp(btc),
          lifecycle: WalletLifecycle.active,
        ),
      );
      await pumpEventQueue();
      expect(loads.where((value) => value.key == btc), hasLength(1));

      // A later frame is still observed: the subscription outlived the failure.
      balancesOf(btc).publish(published(btc, 9));
      await pumpEventQueue();
      expect(observation.balance(context, btc), BigInt.from(9));
      expect(loads.where((value) => value.key == btc), hasLength(1));
    },
  );

  test('a stale frame stays readable while its sync is pending', () async {
    initializing.complete(const Ok(null));
    await startup.start();
    await until(() => loads.length == 2);
    final observation = balances.observation;
    final context = observation.current;
    if (context == null) throw StateError('Expected an admitted catalogue');

    balancesOf(btc).publish(published(btc, 54321));
    await pumpEventQueue();
    expect(observation.balance(context, btc), BigInt.from(54321));

    // A sync pending at the same stamp keeps the last coherent amount.
    revisions.add(
      WalletRevisionState(
        stamp: stamp(btc),
        lifecycle: WalletLifecycle.pendingWrite,
      ),
    );
    await pumpEventQueue();
    expect(observation.balance(context, btc), BigInt.from(54321));
    expect(opens, 2);

    balancesOf(btc).publish(published(btc, 54322));
    await pumpEventQueue();
    expect(observation.balance(context, btc), BigInt.from(54322));
  });

  test(
    'an unavailable value reads null, never zero, and reloads nothing',
    () async {
      initializing.complete(const Ok(null));
      await startup.start();
      await until(() => loads.length == 2);
      final observation = balances.observation;
      final context = observation.current;
      if (context == null) throw StateError('Expected an admitted catalogue');

      balancesOf(btc).publish(published(btc, 54321));
      await pumpEventQueue();
      expect(observation.balance(context, btc), BigInt.from(54321));

      balancesOf(btc).publish(null);
      await pumpEventQueue();
      expect(observation.balance(context, btc), isNull);
      expect(opens, 2);
      expect(loads.where((value) => value.key == btc), hasLength(1));
      expect(observation.balance(context, btc), isNull);
    },
  );

  test('retire hides every amount and cancels its subscription', () async {
    initializing.complete(const Ok(null));
    await startup.start();
    await until(() => loads.length == 2);
    balancesOf(btc).publish(published(btc, 54321));
    await pumpEventQueue();
    final observation = balances.observation;
    final context = observation.current;
    if (context == null) throw StateError('Expected an admitted catalogue');
    expect(observation.balance(context, btc), BigInt.from(54321));

    changing = true;
    transitions.add(true);
    await pumpEventQueue();
    expect(observation.current, isNull);
    expect(observation.balance(context, btc), isNull);
    expect(balancesOf(btc).listens, 1);
    expect(balancesOf(btc).cancels, 1);

    // Sync still holds and republishes the frame: nothing here serves it.
    changing = false;
    balancesOf(btc).publish(published(btc, 54321));
    await pumpEventQueue();
    expect(observation.balance(context, btc), isNull);
    expect(observation.current, isNull);
  });

  test('a generation change replaces the handle and loads it again', () async {
    initializing.complete(const Ok(null));
    await startup.start();
    await until(() => loads.length == 2);
    balancesOf(btc).publish(published(btc, 54321));
    await pumpEventQueue();
    final observation = balances.observation;
    final context = observation.current;
    if (context == null) throw StateError('Expected an admitted catalogue');

    // The committed state announces a re-import; no unavailable value is
    // published for the old generation.
    final previous = balancesOf(btc);
    generations[btc] = 2;
    values[btc] = _Balances();
    revisions.add(
      WalletRevisionState(
        stamp: testRevision(key: btc, generation: 2, revision: 1),
        lifecycle: WalletLifecycle.active,
      ),
    );
    await until(() => loads.where((value) => value.key == btc).length == 2);
    expect(loads.last.key, btc);
    expect(
      loads.last.revision,
      testRevision(key: btc, generation: 2, revision: 1),
    );
    expect(previous.cancels, 1);
    expect(balancesOf(btc).listens, 1);
    // The new generation has published nothing yet: null, never the old total.
    expect(observation.balance(context, btc), isNull);

    balancesOf(btc).publish(published(btc, 7));
    await pumpEventQueue();
    expect(observation.balance(context, btc), BigInt.from(7));

    // An unavailable value of the current generation never loops a reload.
    balancesOf(btc).publish(null);
    await pumpEventQueue();
    expect(loads, hasLength(3));
    expect(observation.balance(context, btc), isNull);
  });

  test('a revision event loads only a key without a current handle', () async {
    initializing.complete(const Ok(null));
    await startup.start();
    await until(() => loads.length == 2);
    await pumpEventQueue();
    void revision(
      WalletKey key,
      WalletLifecycle lifecycle, {
      int generation = 1,
    }) => revisions.add(
      WalletRevisionState(
        stamp: testRevision(key: key, generation: generation, revision: 1),
        lifecycle: lifecycle,
      ),
    );

    revision(btc, WalletLifecycle.active);
    revision(outside, WalletLifecycle.active);
    revision(testnet, WalletLifecycle.active);
    revision(btc, WalletLifecycle.pendingWrite);
    await pumpEventQueue();
    expect(loads, hasLength(2));
    expect(opens, 2);
  });

  test(
    'replacement captured during a drain never follows the next grant',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      var started = 0;
      beforeLoad = (key) async {
        started++;
        if (started == 2) entered.complete();
        await release.future;
      };
      initializing.complete(const Ok(null));
      await startup.start();
      await entered.future;
      final observation = balances.observation;
      final context = observation.current;
      if (context == null) throw StateError('Expected an admitted catalogue');
      // Both selected wallets are in flight under the grant about to be
      // replaced; neither may continue under the next one.
      final retired = loads.toList();
      expect(retired.map((value) => value.key), unorderedEquals([btc, liquid]));
      final original = retired.first;
      try {
        expect(await inventory.lock(), isTrue);
        valueOf(await inventory.resumeUnprotected());
        startup.confirmUnlock();
        expect(await inventory.lock(), isTrue);
        valueOf(await inventory.resumeUnprotected()); // Not confirmed.
      } finally {
        beforeLoad = null;
        release.complete();
      }
      await pumpEventQueue();
      expect(observation.isCurrent(context), isFalse);
      expect(loads, retired);
      startup.confirmUnlock();
      await pumpEventQueue();
      expect(loads.skip(retired.length).map((value) => value.key), [
        btc,
        liquid,
      ]);
      expect(loads.last.catalogue.grant, isNot(same(original.catalogue.grant)));
    },
  );

  test(
    'warm no-PIN completion can precede its verified automatic reopen',
    () async {
      initializing.complete(const Ok(null));
      await startup.start();
      await pumpEventQueue();
      expect(loads, hasLength(2));
      expect(await inventory.lock(), isTrue);
      startup.confirmUnlock();
      await pumpEventQueue();
      expect(loads, hasLength(2));
      valueOf(await inventory.resumeUnprotected());
      await pumpEventQueue();
      expect(loads.skip(2).map((value) => value.key), [btc, liquid]);
      expect(initializations, 1);
    },
  );

  test('catalogue commits and A-B-A retire a suspended selection', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    beforeSelection = () async {
      entered.complete();
      await release.future;
    };
    initializing.complete(const Ok(null));
    await startup.start();
    await entered.future;
    final initial = selections.single;
    try {
      valueOf(await inventory.registerWallet(watchOnlyWallet('unrelated')));
      changing = true;
      transitions.add(true);
      network = NetworkEnv.testnet;
      changing = false;
      transitions.add(false);
      changing = true;
      transitions.add(true);
      network = NetworkEnv.regtest;
      changing = false;
      transitions.add(false);
    } finally {
      beforeSelection = null;
      release.complete();
    }
    await pumpEventQueue();
    expect(selections, hasLength(2));
    expect(selections.last.generation, greaterThan(initial.generation));
    expect(loads.map((value) => value.key), [btc, liquid]);
    valueOf(
      await inventory.setWalletProperties(
        id: 'unrelated',
        label: 'renamed',
        birthday: null,
        isDefault: false,
      ),
    );
    await pumpEventQueue();
    expect(loads.skip(2).map((value) => value.key), [btc, liquid]);
    expect(loads, hasLength(4));
  });

  test('dispose retires then drains without closing Sync', () async {
    // Proving Sync still answers after dispose needs its real owner open.
    allowNativeOpen = true;
    final entered = Completer<void>();
    final release = Completer<void>();
    beforeLoad = (key) async {
      if (key != btc) return;
      entered.complete();
      await release.future;
    };
    initializing.complete(const Ok(null));
    await startup.start();
    await entered.future;
    final context = balances.observation.current;
    if (context == null) throw StateError('Expected an admitted catalogue');
    var changes = 0;
    final subscription = balances.observation.changes.listen((_) => changes++);
    addTearDown(subscription.cancel);
    var drained = false;
    final disposing = startup.dispose();
    expect(startup.dispose(), same(disposing));
    final observed = disposing.then((_) => drained = true);
    try {
      await pumpEventQueue();
      // Liquid already finished on its own; disposal waits for the held
      // Bitcoin load instead of cancelling it midway.
      expect(drained, isFalse);
      expect(balances.observation.isCurrent(context), isFalse);
      expect(loads.where((value) => value.key == btc), hasLength(1));
    } finally {
      release.complete();
    }
    await observed;
    // Disposal waited for every in-flight task, and started none after retire.
    expect(loads, hasLength(2));
    expect(loads.where((value) => value.key == btc), hasLength(1));
    expect(loads.where((value) => value.key == liquid), hasLength(1));
    final retiredChanges = changes;
    balancesOf(btc).publish(published(btc, 5));
    balancesOf(liquid).publish(published(liquid, 6));
    await pumpEventQueue();
    // A retired observation never publishes or loads again.
    expect(changes, retiredChanges);
    expect(loads, hasLength(2));
    // Sync stays open: the runtime still resolves a handle instead of
    // reporting a closed owner. No such wallet is registered, so the metadata
    // read is the expected not-found, not [SyncClosedFailure].
    switch (await native.wallet(btc)) {
      case Err(failure: SyncClosedFailure()):
        fail('dispose must not close the shared Sync owner');
      case Err(failure: final failure):
        expect(failure, isA<SyncNotFoundFailure>());
      case Ok():
        break;
    }
  });

  testWidgets('real PIN gate then warm unlock returns to a non-Home URI', (
    tester,
  ) async {
    final services = GetIt.asNewInstance();
    late AccessFeature feature;
    await tester.runAsync(() async {
      valueOf(await inventory.setCredential('4315'));
      expect(await inventory.lock(), isTrue);
      feature = AccessFeature.mount(
        services: services,
        inventory: inventory,
        onUnlocked: (_) => fail('Warm override must bypass default route'),
        onBackUp: (_) async {},
      );
    });
    addTearDown(services.reset);
    final state = _StartupBloc();
    when(() => state.state).thenReturn(
      const AppStartupState.success(
        isPinCodeSet: true,
        hasDefaultWallets: true,
      ),
    );
    when(() => state.stream).thenAnswer((_) => const Stream.empty());
    final localizations = [
      AccessLocalizations.delegate,
      bullUiLocalizationsDelegate,
      ...GlobalMaterialLocalizations.delegates,
    ];
    final theme = AppTheme.themeData(AppThemeType.light);
    Future<void> untilReady(bool Function() ready) async {
      // Pump both the widget's fake clock and the real owner IO. The PIN gate
      // derives Argon2id in an isolate, so the wait is bounded by real elapsed
      // time: a fixed pump count expires on a loaded runner while a
      // verification is still running and then fails on a healthy unlock.
      final elapsed = Stopwatch()..start();
      while (!ready() && elapsed.elapsed < const Duration(seconds: 30)) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
      }
      expect(ready(), isTrue);
    }

    Future<void> pin(String digits) async {
      final bloc = tester
          .element(find.byType(PinCodeUnlockInputView))
          .read<AppUnlockBloc>();
      await untilReady(() => bloc.state.status == AppUnlockStatus.inProgress);
      for (final digit in digits.split('')) {
        bloc.add(AppUnlockPinCodeNumberAdded(int.parse(digit)));
      }
      await untilReady(() => bloc.state.pinCode.length == digits.length);
      bloc.add(const AppUnlockSubmitted());
      await untilReady(
        () =>
            bloc.state.status == AppUnlockStatus.success ||
            bloc.state.showError,
      );
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        localizationsDelegates: localizations,
        home: BlocProvider<AppStartupBloc>.value(
          value: state,
          child: AppStartupWidget(
            app: const SizedBox.shrink(),
            onUnlocked: startup.start,
            splash: const SizedBox.shrink(),
            openOnboarding: () {},
            logs: () => throw StateError('Unexpected failure'),
          ),
        ),
      ),
    );
    await pin('9999');
    expect(initializations, 0);
    expect(loads, isEmpty);
    initializing.complete(const Ok(null));
    await pin('4315');
    expect(initializations, 1);
    expect(loads.map((value) => value.key), [btc, liquid]);

    await tester.runAsync(() async {
      expect(await inventory.lock(), isTrue);
    });
    final uri = Uri.parse('/settings?tab=network');
    final router = GoRouter(
      initialLocation: uri.toString(),
      routes: [
        GoRoute(
          path: '/settings',
          builder: (_, _) => const Scaffold(body: Text('Settings detail')),
        ),
        ...feature.routes.root,
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: theme,
        localizationsDelegates: localizations,
      ),
    );
    var restored = 0;
    final routeRequests = <Uri>[];
    router.routeInformationProvider.addListener(
      () => routeRequests.add(router.routeInformationProvider.value.uri),
    );
    returnAfterWalletUnlock(
      router,
      uri,
      startup,
      onRestored: () {
        restored++;
        expect(inventory.isLocked, isFalse);
        expect(routeRequests.last, uri);
      },
    ).go(router);
    await tester.pumpAndSettle();
    expect(restored, 0);
    await pin('4315');
    expect(restored, 1);
    expect(find.text('Settings detail'), findsOneWidget);
    expect(router.routerDelegate.currentConfiguration.uri, uri);
    expect(initializations, 1);
    expect(loads.skip(2).map((value) => value.key), [btc, liquid]);
  });
}
