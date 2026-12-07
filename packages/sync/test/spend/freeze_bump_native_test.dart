import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:sync/src/data/datasources/spend_gate_store_datasource.dart';
import 'package:sync/src/data/native_store_paths.dart' show spendGateStorePath;
import 'package:sync/src/data/write/datasources/bdk_wallet_store_datasource.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;
import 'package:sync/write.dart';

import '../support/connections.dart';
import '../support/electrum_fixture.dart';
import '../support/native_spend_fixture.dart';
import '../support/regtest_wallet.dart';

// A real BDK fee bump that cannot be paid by its original inputs must add one.
// The paired controls show that the native lock is what keeps a frozen coin
// out: the same bump takes the coin when it is not locked, refuses when it is
// the only one, and takes an alternative when there is one. The funding
// transaction is synthetic and nothing reaches a network.

/// BIP173's testnet P2WPKH vector, outside the test wallet.
const _recipient = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

String _hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

void main() {
  late Directory dir;
  late ForegroundStores stores;
  late BitcoinWalletDescriptor wallet;
  late MemoryFreezeStore labels;
  late Outpoint original;
  late Outpoint frozen;
  late Outpoint alternative;
  late String originalTxid;

  T ok<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => fail('Unexpected ${failure.logCode}'),
  };

  SyncFailure err<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok() => fail('Expected a failure'),
    Err(:final failure) => failure,
  };

  T onStore<T>(T Function(BdkWalletStoreDatasource store) body) {
    final store = BdkWalletStoreDatasource.load(
      nativeWalletStoragePath(dir.path, wallet.key),
      wallet,
    );
    try {
      final result = body(store);
      store.persist();
      return result;
    } finally {
      store.close();
    }
  }

  Set<Outpoint> locked() => onStore((store) => store.lockedOutpoints());

  Future<int> generation() async =>
      ok(await stores.revisions.read(wallet.key)).stamp.generation;

  /// A wallet of three confirmed coins, and an unconfirmed, observed spend of
  /// the smallest one that its owner cannot afford to bump alone.
  Future<void> open() async {
    labels = MemoryFreezeStore();
    stores = openForeground(
      documentsDirectory: dir.path,
      catalog: SingleWalletCatalog(wallet),
      reservedAddresses: NoReservedAddresses(),
      freezes: labels,
      inputReservations: NoInputReservations(),
      connections: FixtureConnections(const []),
      spendSessions: VerifiedSpendSessions(dir.path),
      spendTransport: (transaction, network) async => switch (transaction) {
        SignedBitcoinTransaction(:final bytes) => Ok(
          decodeBitcoinTransaction(bytes).txid,
        ),
        _ => const Err(SyncInvalidTransactionFailure()),
      },
    );
    ok(await stores.writer.create(wallet.key, expectedGeneration: 0));
    // A fee bump only adds confirmed coins, so the fixture chain confirms the
    // wallet's three coins T1 (100,000), T2 (50,000) and T3 (30,000).
    final scripts = onStore(
      (store) => {
        for (var index = 0; index < 6; index++)
          'ext$index': _hex(
            store.wallet
                .peekAddress(keychain: bdk.KeychainKind.external_, index: index)
                .address
                .scriptPubkey()
                .toBytes(),
          ),
        for (var index = 0; index < 3; index++)
          'int$index': _hex(
            store.wallet
                .peekAddress(keychain: bdk.KeychainKind.internal, index: index)
                .address
                .scriptPubkey()
                .toBytes(),
          ),
      },
    );
    final fixture = await ElectrumFixture.start(scripts);
    addTearDown(fixture.close);
    await fixture.load('confirmed-coins', 1);
    final synced = await foregroundSync(
      dir.path,
      FixtureConnections([fixture.url]),
    ).execute(wallet);
    expect(synced, isA<Ok>());
    final coins = onStore((store) => store.wallet.listUnspent());
    Outpoint coin(int value) {
      final found = coins.singleWhere((c) => c.txout.value.toSat() == value);
      return (txId: found.outpoint.txid.toString(), vout: found.outpoint.vout);
    }

    original = coin(30000);
    frozen = coin(100000);
    alternative = coin(50000);

    final spend = ok(
      await stores.spend.build(
        wallet.key,
        await generation(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 25000)],
          fee: SpendFeeRate(500),
          selected: [original],
          selectedOnly: true,
        ),
      ),
    );
    expect(spend.inputs, [original]);
    final signed = signWithVector(spend.encoded);
    final receipt = ok(
      await stores.spend.broadcast(spend.signed(SignedPsbt(signed))),
    );
    originalTxid = receipt.txid;
    final transaction = decodeBitcoinPsbt(signed);
    onStore(
      (store) => store.wallet.applyUnconfirmedTxs(
        unconfirmedTxs: [
          bdk.UnconfirmedTx(
            tx: bdk.Transaction(transactionBytes: transaction.bytes),
            lastSeen: 2,
          ),
        ],
      ),
    );
    final gate = SpendGateStoreDatasource.openExisting(
      spendGateStorePath(dir.path),
    );
    try {
      gate.observed(wallet, spend.revision.generation, {receipt.txid});
    } finally {
      gate.close();
    }
  }

  Future<Result<UnsignedSpend, SyncFailure>> bump() async => stores.spend.bump(
    wallet.key,
    await generation(),
    // Far above what the original's 1,000 sat margin can pay.
    BumpFeeRequest(txid: originalTxid, fee: SpendFeeRate(20000)),
  );

  Future<void> freeze(Outpoint outpoint) async => ok(
    await stores.freezes.freeze([
      FrozenOutpoint(outpoint, origin: wallet.key.id),
    ]),
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('freeze-bump-');
    // The Electrum fixture's synthetic chain is a testnet one.
    final vector = regtestDescriptor();
    wallet = BitcoinWalletDescriptor(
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

  tearDown(() async {
    await stores.close();
    dir.deleteSync(recursive: true);
  });

  test('control: the bump takes the coin when it is not frozen and no other coin is free', () async {
    await open();
    await freeze(alternative);

    final spend = ok(await bump());

    expect(spend.inputs, containsAll([original, frozen]));
    expect(locked(), {alternative});
  });

  test(
    'control: the bump refuses when the frozen coin is the only one',
    () async {
      await open();
      await freeze(alternative);
      await freeze(frozen);

      expect(err(await bump()), isA<SyncInsufficientFundsFailure>());
      expect(locked(), {frozen, alternative});
    },
  );

  test('the bump adds an alternative coin, never the frozen one', () async {
    await open();
    await freeze(frozen);

    final spend = ok(await bump());

    expect(spend.inputs, containsAll([original, alternative]));
    expect(spend.inputs, isNot(contains(frozen)));
    // The bump's own staging reached no lock: only the user freeze is kept.
    expect(locked(), {frozen});
  });

  test('a frozen original input refuses the bump', () async {
    await open();
    await freeze(original);
    expect(locked(), {original});

    final failure = err(await bump());

    expect(failure, isA<SyncProtectedInputsFailure>());
    expect((failure as SyncProtectedInputsFailure).frozen, {original});
    expect(locked(), {original});
  });

  test('locks are unchanged after a reopen of the store', () async {
    await open();
    await freeze(frozen);
    ok(await bump());

    await stores.close();
    stores = openForeground(
      documentsDirectory: dir.path,
      catalog: SingleWalletCatalog(wallet),
      reservedAddresses: NoReservedAddresses(),
      freezes: labels,
      inputReservations: NoInputReservations(),
      connections: FixtureConnections(const []),
      spendSessions: VerifiedSpendSessions(dir.path),
    );
    expect(locked(), {frozen});
    ok(await bump());
    expect(locked(), {frozen});
  });
}
