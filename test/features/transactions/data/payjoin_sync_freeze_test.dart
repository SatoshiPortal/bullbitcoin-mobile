import 'dart:io';
import 'dart:typed_data';

import 'package:ark/funding.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:labels/setup.dart' show LabelsSetup;
import 'package:labels/testing.dart';
import 'package:legacy_storage/coordination.dart' show RuntimeAdmission;
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sync/protocol.dart';
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';
import 'package:transactions/testing.dart';
import 'package:transactions/setup.dart' show mountPayjoin;

import '../../../../packages/sync/test/support/connections.dart';
import '../../../../packages/sync/test/support/electrum_fixture.dart';
import '../../../../packages/sync/test/support/regtest_wallet.dart';

const _network = BitcoinNetwork.testnet;
final _key = WalletKey(id: 'payjoin-freeze-fixture', network: _network);

final class _Inventory extends Fake implements WalletInventory {
  @override
  Future<Result<WalletRegistration, SecretFailure>> readWallet(
    String id,
  ) async => Ok(walletRegistrationForTesting(id: id, network: _network));
}

final class _Reservations implements InputReservationPort {
  final held = <InputReservation>[];
  int reads = 0;

  @override
  Future<Result<List<InputReservation>, SyncFailure>> reservations() async {
    reads++;
    return Ok(List.of(held));
  }
}

T _value<T>(Result<T, SyncFailure> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final failure) => fail('Unexpected ${failure.logCode}'),
};

Map<String, String> _scripts(BitcoinWalletDescriptor descriptor) {
  final external = bdk.Descriptor(
    descriptor: descriptor.externalDescriptor,
    networkKind: bdk.NetworkKind.test,
  );
  final internal = bdk.Descriptor(
    descriptor: descriptor.internalDescriptor,
    networkKind: bdk.NetworkKind.test,
  );
  final persister = bdk.Persister.newInMemory();
  final wallet = bdk.Wallet(
    descriptor: external,
    changeDescriptor: internal,
    network: bdk.Network.testnet,
    persister: persister,
    lookahead: 25,
  );
  String scriptAt(bdk.KeychainKind keychain, int index) {
    final addr = wallet.peekAddress(keychain: keychain, index: index).address;
    final script = addr.scriptPubkey();
    try {
      return script
          .toBytes()
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
    } finally {
      script.dispose();
      addr.dispose();
    }
  }

  try {
    return {
      for (var i = 0; i < 6; i++)
        'ext$i': scriptAt(bdk.KeychainKind.external_, i),
      for (var i = 0; i < 3; i++)
        'int$i': scriptAt(bdk.KeychainKind.internal, i),
    };
  } finally {
    wallet.dispose();
    persister.dispose();
    external.dispose();
    internal.dispose();
  }
}

// Structurally valid fixture transaction spending the given outpoint. The
// loopback server records every relay attempt, without validating signatures.
Uint8List _fallbackBytes(Outpoint input) {
  final txid = [
    for (var i = 0; i < input.txId.length; i += 2)
      int.parse(input.txId.substring(i, i + 2), radix: 16),
  ];
  final vout = ByteData(4)..setUint32(0, input.vout, Endian.little);
  return Uint8List.fromList([
    2,
    0,
    0,
    0,
    1,
    ...txid.reversed,
    ...vout.buffer.asUint8List(),
    0,
    255,
    255,
    255,
    255,
    1,
    1,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    1,
    0x51,
    0,
    0,
    0,
    0,
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ElectrumFixture server;
  late FixtureConnections connections;
  late BitcoinWalletDescriptor descriptor;
  late Sync runtime;
  late ElectrumSync engine;
  late FreezeStorePort freezes;
  late _Reservations reservations;
  late PayjoinWalletPort walletPort;
  late BitcoinCoin frozen;
  late BitcoinCoin free;
  late Directory root;

  Set<Outpoint> persistedLocks() {
    final db = sqlite3.open(
      nativeWalletStoragePath(root.path, _key),
      mode: OpenMode.readOnly,
    );
    try {
      return {
        for (final row in db.select(
          'SELECT txid, vout FROM bdk_wallet_locked_outpoints',
        ))
          (txId: row['txid'] as String, vout: row['vout'] as int),
      };
    } finally {
      db.close();
    }
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('payjoin-sync-freeze-');
    addTearDown(() => root.delete(recursive: true));
    final vector = regtestDescriptor();
    descriptor = BitcoinWalletDescriptor(
      key: _key,
      scriptType: vector.scriptType,
      origin: vector.origin,
      externalDescriptor: vector.externalDescriptor,
      internalDescriptor: vector.internalDescriptor,
    );
    server = await ElectrumFixture.start(_scripts(descriptor));
    addTearDown(server.close);
    // The loopback server can hold history replies during SQLite mutations.
    connections = FixtureConnections([
      server.url,
    ], timeout: const Duration(seconds: 10));
    final database = LabelsDatabase(
      NativeDatabase(File('${root.path}/labels.sqlite')),
    );
    addTearDown(database.close);
    freezes = createLabelsForTesting(
      database: database,
      listAttributedFreezes: () => fail('Unexpected backup read'),
      freezeAttributedOutpoints: (_) => fail('Unexpected backup write'),
      openWallet: (_) => fail('Unexpected backup wallet'),
    ).freezes;
    reservations = _Reservations();
    engine = ElectrumSync(
      connections: connections,
      documentsDirectory: () async => root.path,
      readRevision: (key) => runtime.readRevision(key),
    );
    runtime = openSync(
      catalog: SingleWalletCatalog(descriptor),
      reserved: NoReservedAddresses(),
      inputReservations: reservations,
      deleteCatalogEntry: (_) async => fail('Unexpected delete'),
      electrum: engine,
      documentsDirectory: () async => root.path,
      freezes: freezes,
      connections: connections,
    );
    addTearDown(() async => _value(await runtime.close()));
    _value(await runtime.create(_key));
    final phase = await server.load('S5-incoming-older-revealed', 1);
    final frozenTxid = phase.ids['T1'] ?? fail('Missing fixture payment');
    _value(
      await runtime.freezeWalletOutpoints(_key, [(txId: frozenTxid, vout: 0)]),
    );
    expect(_value(await engine.execute(descriptor)).mode, SyncMode.initialScan);
    final wallet = _value(await runtime.wallet(_key));
    _value(await wallet.load());
    final coins =
        wallet.snapshot?.coins?.all.whereType<BitcoinCoin>() ??
        fail('Expected snapshot coins');
    frozen = coins.singleWhere((coin) => coin.outpoint.txId == frozenTxid);
    free = coins.singleWhere((coin) => coin.outpoint.txId == phase.ids['T2']);
    expect(frozen.frozen, isTrue);
    expect(free.frozen, isFalse);
    walletPort = PayjoinWalletAdapter(
      Secrets(
        authority: unlockedSessionAuthority(),
        scratchDirectory: () async => root.path,
      ),
      runtime.wallet,
      _Inventory(),
      const ArkFundingSigningGuard(authority: null),
      captureOwnership: runtime.capturePayjoinOwnership,
      annotatePayjoin: runtime.annotatePayjoin,
    );
  });

  test('Payjoin proposals cannot select a frozen input after detached sync and refetch', () async {
    await server.advanceTip();
    expect(
      _value(await engine.execute(descriptor)).mode,
      SyncMode.revealedScripts,
    );
    await server.requests();
    final paused = await server.pauseNextHistory();
    final discovery = engine.execute(descriptor, discover: true);
    try {
      await paused.reached.timeout(const Duration(seconds: 5));
      _value(await runtime.receive(_key, advance: true));
      // Hold the response beyond the shared fixture's default read timeout.
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    } finally {
      await paused.resume();
      await discovery;
    }
    expect(_value(await discovery).mode, SyncMode.discovery);
    expect((await server.requests()).counts['blockchain.headers.subscribe'], 4);
    final targeted = _value(
      await engine.execute(
        descriptor,
        targets: [
          SyncTransactionTarget(
            txid: frozen.outpoint.txId,
            outputScripts: [frozen.scriptPubkey],
          ),
        ],
      ),
    );
    expect(targeted.mode, SyncMode.targeted);
    expect(targeted.visibleTransactionIds, contains(frozen.outpoint.txId));
    expect(_value(await freezes.readAll()).map((row) => row.outpoint), [
      frozen.outpoint,
    ]);

    final blocked = await runtime.reservePayjoinInputs(
      _key,
      inputs: {frozen.outpoint},
      sessionId: 'proposal',
      persist: () => fail('A frozen input must not reach proposal storage'),
    );
    expect(
      blocked,
      isA<Err<void, SyncFailure>>().having(
        (result) => result.failure,
        'protection',
        isA<SyncProtectedInputsFailure>().having(
          (failure) => failure.frozen,
          'frozen',
          {frozen.outpoint},
        ),
      ),
    );

    final candidates = await walletPort.spendableUtxos(
      walletId: _key.id,
      network: _network,
    );
    expect(candidates.coins.map((coin) => coin.outpoint), [free.outpoint]);
    final selected = candidates.coins.single.outpoint;
    expect(
      await runtime.reservePayjoinInputs(
        _key,
        inputs: {selected},
        sessionId: 'proposal',
        persist: () async => reservations.held.add(
          InputReservation(
            outpoint: selected,
            protocol: 'payjoin',
            session: 'proposal',
            walletId: _key.id,
            network: _network,
            state: 'proposed',
          ),
        ),
      ),
      isA<Ok<void, SyncFailure>>(),
    );
    expect(reservations.held.single.outpoint, free.outpoint);
    expect(persistedLocks(), {frozen.outpoint});
  });

  for (final freezing in [true, false]) {
    test(
      '${freezing ? 'freeze' : 'unfreeze'} of a known coin during detached fetch forces one refetch',
      () async {
        await server.advanceTip();
        expect(
          _value(await engine.execute(descriptor)).mode,
          SyncMode.revealedScripts,
        );
        expect(persistedLocks(), {frozen.outpoint});
        final before = _value(await runtime.readRevision(_key)).stamp;
        final changed = freezing ? free.outpoint : frozen.outpoint;
        final locked = freezing
            ? {frozen.outpoint, free.outpoint}
            : <Outpoint>{};
        await server.requests();
        final paused = await server.pauseNextHistory();
        final discovery = engine.execute(descriptor, discover: true);
        try {
          await paused.reached.timeout(const Duration(seconds: 5));
          if (freezing) {
            _value(await runtime.freezeWalletOutpoints(_key, [changed]));
          } else {
            _value(await runtime.unfreezeOutpoints([changed]));
          }
          final after = _value(await runtime.readRevision(_key)).stamp;
          expect(after.sameLifecycle(before), isTrue);
          expect(after.isAtOrAfter(before), isTrue);
          expect(after, isNot(before));
          expect(persistedLocks(), locked);
        } finally {
          await paused.resume();
          await discovery;
        }
        expect(_value(await discovery).mode, SyncMode.discovery);
        // The initial and follow-up scan each have a header request; both
        // are fetched again once after the old basis is rejected.
        expect(
          (await server.requests()).counts['blockchain.headers.subscribe'],
          4,
        );
        expect(persistedLocks(), locked);
        final wallet = _value(await runtime.wallet(_key));
        _value(await wallet.load());
        expect(
          wallet.snapshot?.coins?.frozen.map((coin) => coin.outpoint),
          unorderedEquals(locked),
        );
      },
    );
  }

  Future<void> checkMountedFallback({required bool loseLabel}) async {
    final locator = GetIt.asNewInstance();
    addTearDown(locator.reset);
    locator.registerSingleton(runtime);
    locator.registerLazySingleton<RuntimeAdmission>(
      () => throw StateError('Payjoin storage is outside this fixture'),
    );
    PayjoinBlockchainPort? composed;
    mountPayjoin(
      locator,
      startRecovery: false,
      onBlockchainComposed: (port) => composed = port,
    );
    expect(
      await locator<PayjoinLifecycle>().resume(),
      isA<Err<void, PayjoinFailure>>(),
    );
    final port = composed ?? fail('Mount did not compose its blockchain port');
    if (loseLabel) {
      // The coin is now known to BDK, so the freeze persists an actual
      // native lock. Remove only the label and do not reopen the wallet
      // before relaying: wallet adoption could restore the missing label.
      _value(await runtime.freezeWalletOutpoints(_key, [frozen.outpoint]));
      final db = sqlite3.open(
        nativeWalletStoragePath(root.path, _key),
        mode: OpenMode.readOnly,
      );
      try {
        expect(
          db.select('SELECT * FROM bdk_wallet_locked_outpoints'),
          hasLength(1),
        );
      } finally {
        db.close();
      }
      _value(await freezes.unfreeze([frozen.outpoint]));
      expect(_value(await freezes.readAll()), isEmpty);
    }
    await server.requests();
    Exception? refusal;
    try {
      await port.broadcastTransaction(
        network: _network,
        transaction: _fallbackBytes(frozen.outpoint),
      );
    } on Exception catch (error) {
      refusal = error;
    }
    final blockedRelays =
        (await server.requests()).counts['blockchain.transaction.broadcast'] ??
        0;
    await port.broadcastTransaction(
      network: _network,
      transaction: _fallbackBytes(free.outpoint),
    );
    expect(
      (await server.requests()).counts['blockchain.transaction.broadcast'],
      1,
    );
    expect(
      (
        refusal is PayjoinSpendBlockedException ? refusal.busy : null,
        blockedRelays,
      ),
      (false, 0),
    );
  }

  test(
    'mounted Payjoin receiver raw fallback never relays a frozen outpoint',
    () => checkMountedFallback(loseLabel: false),
  );
  test(
    'mounted Payjoin receiver raw fallback refuses a native-only frozen outpoint',
    () => checkMountedFallback(loseLabel: true),
  );
}
