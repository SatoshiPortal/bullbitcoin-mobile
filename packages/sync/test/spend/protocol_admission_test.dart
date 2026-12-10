import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/write/datasources/bdk_wallet_store_datasource.dart';
import 'package:sync/src/data/write/native_wallet_writer_repository.dart';
import 'package:sync/src/data/write/spend/native_spend.dart';
import 'package:sync/src/domain/spend.dart' show signedForRevision;
import 'package:sync/src/domain/wallet_revision.dart'
    show internalWalletRevision, internalWalletRevisionNumbers;
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;
import 'package:sync/write.dart';

import '../support/connections.dart';
import '../support/electrum_fixture.dart';
import '../support/native_spend_fixture.dart';
import '../support/regtest_wallet.dart';

const _foreignAddress = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

String _hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BullSdk.init);

  late Directory dir;
  late BitcoinWalletDescriptor descriptor;

  T ok<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => fail('Unexpected ${failure.logCode}'),
  };

  SyncFailure err<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok() => fail('Expected failure'),
    Err(:final failure) => failure,
  };

  setUp(() {
    dir = Directory.systemTemp.createTempSync('protocol-admission-');
    final vector = regtestDescriptor();
    descriptor = BitcoinWalletDescriptor(
      key: WalletKey(
        id: 'published-vector:testnet',
        network: BitcoinNetwork.testnet,
      ),
      scriptType: vector.scriptType,
      origin: vector.origin,
      externalDescriptor: vector.externalDescriptor,
      internalDescriptor: vector.internalDescriptor,
    );
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<
    ({
      ElectrumFixture fixture,
      WalletNativeRuntime runtime,
      ForegroundStores stores,
      _Reservations reservations,
      MemoryFreezeStore freezes,
      WalletRevision revision,
      Outpoint coinA,
      String ownAddress,
      Uint8List ownScript,
      Uint8List foreignScript,
    })
  >
  openFundedRuntime() async {
    final key = descriptor.key;
    final freezes = MemoryFreezeStore();
    final reservations = _Reservations();
    late ForegroundStores stores;
    final connections = FixtureConnections(const []);
    final runtime = WalletNativeRuntime.open(
      catalog: SingleWalletCatalog(descriptor),
      reserved: NoReservedAddresses(),
      inputReservations: reservations,
      deleteCatalogEntry: (_) async => const Ok(null),
      sync: ElectrumSync(
        connections: connections,
        documentsDirectory: () async => dir.path,
        readRevision: (_) async => throw StateError('unused'),
      ),
      documentsDirectory: () async => dir.path,
      freezes: freezes,
      connections: connections,
      onStoresOpened: (opened) => stores = opened,
    );
    addTearDown(runtime.close);
    ok(await runtime.initialize());

    final store = BdkWalletStoreDatasource.load(
      nativeWalletStoragePath(dir.path, key),
      descriptor,
    );
    final scripts = <String, String>{};
    late String ownAddress;
    late Uint8List ownScript;
    try {
      for (var i = 0; i < 6; i++) {
        final ext = store.wallet.peekAddress(
          keychain: bdk.KeychainKind.external_,
          index: i,
        );
        final script = ext.address.scriptPubkey();
        final bytes = Uint8List.fromList(script.toBytes());
        scripts['ext$i'] = _hex(bytes);
        if (i == 3) {
          ownAddress = ext.address.toString();
          ownScript = bytes;
        }
        script.dispose();
        ext.address.dispose();
      }
      for (var i = 0; i < 3; i++) {
        final internal = store.wallet.peekAddress(
          keychain: bdk.KeychainKind.internal,
          index: i,
        );
        final script = internal.address.scriptPubkey();
        scripts['int$i'] = _hex(script.toBytes());
        script.dispose();
        internal.address.dispose();
      }
    } finally {
      store.close();
    }

    final foreignAddr = bdk.Address(
      address: _foreignAddress,
      network: bdk.Network.testnet,
    );
    final foreignScriptObj = foreignAddr.scriptPubkey();
    final foreignScript = Uint8List.fromList(foreignScriptObj.toBytes());
    foreignScriptObj.dispose();
    foreignAddr.dispose();

    final fixture = await ElectrumFixture.start(scripts);
    addTearDown(fixture.close);
    await fixture.load('confirmed-coins', 1);
    ok(
      await foregroundSync(
        dir.path,
        FixtureConnections([fixture.url]),
      ).execute(descriptor),
    );
    ok(await runtime.refreshAllLocalStates());
    final rev = ok(await stores.revisions.read(key)).stamp;
    final storeAfter = BdkWalletStoreDatasource.load(
      nativeWalletStoragePath(dir.path, key),
      descriptor,
    );
    late Outpoint coinA;
    try {
      final utxos = storeAfter.wallet.listUnspent();
      coinA = (
        txId: utxos.first.outpoint.txid.toString(),
        vout: utxos.first.outpoint.vout,
      );
    } finally {
      storeAfter.close();
    }

    return (
      fixture: fixture,
      runtime: runtime,
      stores: stores,
      reservations: reservations,
      freezes: freezes,
      revision: rev,
      coinA: coinA,
      ownAddress: ownAddress,
      ownScript: ownScript,
      foreignScript: foreignScript,
    );
  }

  test('UnsignedSpend.isToSelf reflects own vs foreign recipients under WriterLock', () async {
    final env = await openFundedRuntime();
    final key = descriptor.key;

    final toForeign = ok(
      await env.stores.spend.build(
        key,
        env.revision,
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_foreignAddress, amountSat: 20000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    expect(toForeign.isToSelf, isFalse);

    final toSelf = ok(
      await env.stores.spend.build(
        key,
        env.revision,
        BitcoinSpendRequest(
          recipients: [SpendRecipient(env.ownAddress, amountSat: 20000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    expect(toSelf.isToSelf, isTrue);
  });

  test(
    'checkBitcoinSelection validates unspentness, freezes, and reservations',
    () async {
      final env = await openFundedRuntime();
      final key = descriptor.key;

      ok(await env.runtime.checkBitcoinSelection(key, {env.coinA}));

      final foreignOutpoint = (txId: 'f' * 64, vout: 0);
      expect(
        err(await env.runtime.checkBitcoinSelection(key, {foreignOutpoint})),
        isA<SyncNoSpendableInputsFailure>(),
      );

      env.reservations.held = [
        InputReservation(
          outpoint: env.coinA,
          protocol: 'payjoin',
          session: 's1',
          walletId: key.id,
          network: BitcoinNetwork.testnet,
          state: 'proposed',
        ),
      ];
      expect(
        err(await env.runtime.checkBitcoinSelection(key, {env.coinA})),
        isA<SyncProtectedInputsFailure>(),
      );
      env.reservations.held = [];

      ok(await env.freezes.freeze([FrozenOutpoint(env.coinA, origin: key.id)]));
      expect(
        err(await env.runtime.checkBitcoinSelection(key, {env.coinA})),
        isA<SyncProtectedInputsFailure>(),
      );
    },
  );

  test('verifyBitcoinPayinOutputs verifies paid amount and non-recipient ownership', () async {
    final env = await openFundedRuntime();
    final key = descriptor.key;
    final thirdPartyScript = Uint8List.fromList([0, 20, ...List.filled(20, 7)]);

    expect(
      ok(
        await env.runtime.verifyBitcoinPayinOutputs(
          key,
          recipientScript: env.foreignScript,
          amountSat: 25000,
          outputs: [
            (scriptPubkey: env.foreignScript, valueSat: 25000),
            (scriptPubkey: env.ownScript, valueSat: 5000),
          ],
        ),
      ),
      isTrue,
    );

    // Underpaid recipient.
    expect(
      ok(
        await env.runtime.verifyBitcoinPayinOutputs(
          key,
          recipientScript: env.foreignScript,
          amountSat: 25000,
          outputs: [
            (scriptPubkey: env.foreignScript, valueSat: 24999),
            (scriptPubkey: env.ownScript, valueSat: 5000),
          ],
        ),
      ),
      isFalse,
    );

    // Non-recipient output goes to a script not owned by the wallet.
    expect(
      ok(
        await env.runtime.verifyBitcoinPayinOutputs(
          key,
          recipientScript: env.foreignScript,
          amountSat: 25000,
          outputs: [
            (scriptPubkey: env.foreignScript, valueSat: 25000),
            (scriptPubkey: thirdPartyScript, valueSat: 5000),
          ],
        ),
      ),
      isFalse,
    );
  });

  test('checkPsbtFunding, capturePayjoinOwnership, annotatePayjoin, reservePayjoinInputs, and RevisionAdmission', () async {
    final env = await openFundedRuntime();
    final key = descriptor.key;

    final spend = ok(
      await env.stores.spend.build(
        key,
        env.revision,
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_foreignAddress, amountSat: 20000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );

    // checkPsbtFunding with matching vs mismatched lifecycle.
    final fundingCheck = ok(
      await env.runtime.checkPsbtFunding(
        key,
        spend.encoded,
        expectedLifecycle: spend.revision,
      ),
    );
    expect(fundingCheck.revision.sameLifecycle(env.revision), isTrue);
    expect(fundingCheck.ownsInputs, isTrue);
    final foreignHex = _hex(env.foreignScript);
    expect(fundingCheck.scriptOwnership[foreignHex], isFalse);
    expect(
      fundingCheck.scriptOwnership.values.where((owned) => owned),
      isNotEmpty,
    );

    final staleRevision = internalWalletRevision(
      key: key,
      generation: internalWalletRevisionNumbers(env.revision).generation + 1,
      revision: 0,
    );
    expect(
      err(
        await env.runtime.checkPsbtFunding(
          key,
          spend.encoded,
          expectedLifecycle: staleRevision,
        ),
      ),
      isA<SyncNotFoundFailure>(),
    );

    // capturePayjoinOwnership loads BDK OwnershipIndex directly.
    final captured = ok(await env.runtime.capturePayjoinOwnership(key));
    expect(captured.revision.sameLifecycle(env.revision), isTrue);
    expect(captured.ownership.ownsScript(env.ownScript), isTrue);
    expect(captured.ownership.ownsScript(env.foreignScript), isFalse);
    expect(captured.ownership.ownsOutpoint(env.coinA), isTrue);

    // annotatePayjoin verifies lifecycle & catalogueIsCurrent under WriterLock.
    final annotated = ok(
      await env.runtime.annotatePayjoin(
        key,
        spend.encoded,
        expectedLifecycle: env.revision,
        catalogueIsCurrent: () => true,
      ),
    );
    expect(annotated, isNotEmpty);
    expect(
      err(
        await env.runtime.annotatePayjoin(
          key,
          spend.encoded,
          expectedLifecycle: staleRevision,
          catalogueIsCurrent: () => true,
        ),
      ),
      isA<SyncNotFoundFailure>(),
    );
    expect(
      err(
        await env.runtime.annotatePayjoin(
          key,
          spend.encoded,
          expectedLifecycle: env.revision,
          catalogueIsCurrent: () => false,
        ),
      ),
      isA<SyncClosedFailure>(),
    );

    // reservePayjoinInputs honors expectedLifecycle & catalogueIsCurrent.
    var persisted = 0;
    expect(
      err(
        await env.runtime.reservePayjoinInputs(
          key,
          inputs: {env.coinA},
          sessionId: 'pj-1',
          expectedLifecycle: env.revision,
          catalogueIsCurrent: () => false,
          persist: () async {
            persisted++;
          },
        ),
      ),
      isA<SyncClosedFailure>(),
    );
    expect(persisted, 0);

    // Broadcast an unconfirmed spend so RevisionAdmission sees both
    // confirmed and unconfirmed txs.
    final signedBytes = signWithVector(spend.encoded);
    final signedTxid = decodeBitcoinPsbt(signedBytes).txid;
    final store = BdkWalletStoreDatasource.load(
      nativeWalletStoragePath(dir.path, key),
      descriptor,
    );
    try {
      final tx = bdk.Transaction(
        transactionBytes: decodeBitcoinPsbt(signedBytes).bytes,
      );
      store.wallet.applyUnconfirmedTxs(
        unconfirmedTxs: [bdk.UnconfirmedTx(tx: tx, lastSeen: 1700000000)],
      );
      store.persist();
      tx.dispose();
    } finally {
      store.close();
    }

    late RevisionAdmission escaped;
    ok(
      await env.runtime.withRevisionAdmission(key, (admission) async {
        escaped = admission;
        expect(admission.revision.sameLifecycle(env.revision), isTrue);
        expect(ok(await admission.ownsScripts([env.ownScript])), isTrue);
        expect(
          ok(await admission.ownsScripts([env.ownScript, env.foreignScript])),
          isFalse,
        );
        final confirmed = ok(await admission.readConfirmedTransactions());
        expect(confirmed, isNotEmpty);
        expect(confirmed.every((tx) => tx.confirmationTime != null), isTrue);
        expect(
          ok(await admission.hasUnconfirmedTransaction(signedTxid)),
          isTrue,
        );
        expect(
          ok(await admission.hasUnconfirmedTransaction('0' * 64)),
          isFalse,
        );
      }),
    );

    // RevisionAdmission fails closed once withRevisionAdmission returns.
    expect(
      err(await escaped.ownsScripts([env.ownScript])),
      isA<SyncClosedFailure>(),
    );
    expect(
      err(await escaped.readConfirmedTransactions()),
      isA<SyncClosedFailure>(),
    );
    expect(
      err(await escaped.hasUnconfirmedTransaction(signedTxid)),
      isA<SyncClosedFailure>(),
    );
  });

  test('Liquid broadcast checks admitted sameLifecycle and key match under WriterLock', () async {
    final liquid = LiquidWalletDescriptor(
      key: WalletKey(id: 'liquid-test', network: LiquidNetwork.testnet),
      scriptType: ScriptType.bip84,
      origin: 'public-fixture',
      combinedCtDescriptor: 'ct(slip77(public),elwpkh(public/liquid/*))',
    );
    final freezes = MemoryFreezeStore();
    final sent = <SignedTransaction>[];
    final stores = openForeground(
      documentsDirectory: dir.path,
      catalog: SingleWalletCatalog(liquid),
      reservedAddresses: NoReservedAddresses(),
      freezes: freezes,
      inputReservations: NoInputReservations(),
      connections: FixtureConnections(const []),
      spendSessions: _LiquidOnlySpendSessions(),
      spendTransport: (tx, _) async {
        sent.add(tx);
        return Ok('b' * 64);
      },
    );
    addTearDown(stores.close);

    final revisions = (stores.writer as NativeWalletWriterRepository).revisions;
    revisions.begin(liquid.key, WriteIntent.create);
    final gen1 = revisions.finish(liquid.key, initializedDescriptor: liquid);
    final gen2 = revisions.record(liquid.key);
    if (gen2 == null) fail('Expected revision record for ${liquid.key}');
    revisions.begin(liquid.key, WriteIntent.delete);
    revisions.finish(liquid.key);
    revisions.begin(liquid.key, WriteIntent.create);
    final current = revisions.finish(liquid.key, initializedDescriptor: liquid);
    expect(
      internalWalletRevisionNumbers(current.stamp).generation,
      greaterThan(internalWalletRevisionNumbers(gen1.stamp).generation),
    );
    expect(
      internalWalletRevisionNumbers(gen2.state.stamp).generation,
      internalWalletRevisionNumbers(gen1.stamp).generation,
    );

    // Stale lifecycle is rejected before sending.
    final staleResult = await stores.spend.broadcast(
      signedForRevision(
        revision: gen1.stamp,
        transaction: const SignedPset('pset-1'),
      ),
    );
    expect(err(staleResult), isA<SyncNotFoundFailure>());
    expect(sent, isEmpty);

    // Current lifecycle succeeds.
    final receipt = ok(
      await stores.spend.broadcast(
        signedForRevision(
          revision: current.stamp,
          transaction: const SignedPset('pset-2'),
        ),
      ),
    );
    expect(receipt.txid, 'b' * 64);
    expect(receipt.durable, isFalse);
    expect(sent, hasLength(1));
  });

  test('WalletNativeRuntime snapshots mutable inputs synchronously before opening services', () async {
    final env = await openFundedRuntime();
    final key = descriptor.key;
    final readyDir = Completer<String>();
    final connections = FixtureConnections(const []);
    final delayedRuntime = WalletNativeRuntime.open(
      catalog: SingleWalletCatalog(descriptor),
      reserved: NoReservedAddresses(),
      inputReservations: env.reservations,
      deleteCatalogEntry: (_) async => const Ok(null),
      sync: ElectrumSync(
        connections: connections,
        documentsDirectory: () => readyDir.future,
        readRevision: (_) async => throw StateError('unused'),
      ),
      documentsDirectory: () => readyDir.future,
      freezes: env.freezes,
      connections: connections,
    );
    addTearDown(delayedRuntime.close);

    final foreignOutpoint = (txId: 'f' * 64, vout: 0);
    final selectedValid = {env.coinA};
    final validSelectionFuture = delayedRuntime.checkBitcoinSelection(
      key,
      selectedValid,
    );
    selectedValid.add(foreignOutpoint);

    final selectedInvalid = {foreignOutpoint};
    final invalidSelectionFuture = delayedRuntime.checkBitcoinSelection(
      key,
      selectedInvalid,
    );
    selectedInvalid.clear();

    final recipientScript = Uint8List.fromList(env.foreignScript);
    final recipientOutputScript = Uint8List.fromList(env.foreignScript);
    final ownOutputScript = Uint8List.fromList(env.ownScript);
    final outputs = [
      (scriptPubkey: recipientOutputScript, valueSat: 25000),
      (scriptPubkey: ownOutputScript, valueSat: 5000),
    ];
    final verifyFuture = delayedRuntime.verifyBitcoinPayinOutputs(
      key,
      recipientScript: recipientScript,
      amountSat: 25000,
      outputs: outputs,
    );
    recipientScript.fillRange(0, recipientScript.length, 0);
    recipientOutputScript.fillRange(0, recipientOutputScript.length, 0);
    ownOutputScript.fillRange(0, ownOutputScript.length, 0);
    outputs.clear();

    final payjoinInputs = {env.coinA};
    var payjoinPersisted = 0;
    final reserveValidFuture = delayedRuntime.reservePayjoinInputs(
      key,
      inputs: payjoinInputs,
      sessionId: 'pj-sync-copy',
      persist: () async {
        payjoinPersisted++;
        env.reservations.held = [
          InputReservation(
            outpoint: env.coinA,
            protocol: 'payjoin',
            session: 'pj-sync-copy',
            walletId: key.id,
            network: BitcoinNetwork.testnet,
            state: 'proposed',
          ),
        ];
      },
    );
    payjoinInputs.clear();

    final payjoinInvalidInputs = {foreignOutpoint};
    final reserveInvalidFuture = delayedRuntime.reservePayjoinInputs(
      key,
      inputs: payjoinInvalidInputs,
      sessionId: 'pj-sync-copy-invalid',
      persist: () async => fail('Must not persist invalid Payjoin input'),
    );
    payjoinInvalidInputs.clear();

    readyDir.complete(dir.path);

    ok(await validSelectionFuture);
    expect(
      err(await invalidSelectionFuture),
      isA<SyncNoSpendableInputsFailure>(),
    );
    expect(ok(await verifyFuture), isTrue);
    ok(await reserveValidFuture);
    expect(payjoinPersisted, 1);
    expect(
      err(await reserveInvalidFuture),
      isA<SyncNoSpendableInputsFailure>(),
    );
  });
}

final class _Reservations implements InputReservationPort {
  List<InputReservation> held = [];

  @override
  Future<Result<List<InputReservation>, SyncFailure>> reservations() async =>
      Ok(held);
}

final class _LiquidOnlySpendSessions implements NativeSpendSessions {
  @override
  Future<NativeBitcoinSpend> bitcoin(BitcoinWalletDescriptor descriptor) =>
      throw UnimplementedError();

  @override
  Future<NativeLiquidSpend> liquid(LiquidWalletDescriptor descriptor) =>
      throw UnimplementedError();

  @override
  List<Outpoint> psetInputs(String pset) => const [(txId: 'tx', vout: 0)];

  @override
  Future<Result<LiquidNetwork, SyncFailure>> liquidAddressNetwork(
    String address,
  ) async => const Ok(LiquidNetwork.testnet);
}
