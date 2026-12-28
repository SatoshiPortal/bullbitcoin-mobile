import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:sqlite3/sqlite3.dart';
import 'package:sync/src/writer/writer_stores.dart';
import 'package:sync/protocol.dart';
import 'package:sync/setup.dart';
import 'package:sync/src/revision/revision_store_datasource.dart';
import 'package:sync/src/writer/native_store_paths.dart';
import 'package:sync/src/revision/sqlite_wallet_revision_reader.dart';
import 'package:sync/src/writer/datasources/bdk_wallet_store_datasource.dart';
import 'package:sync/src/writer/native_write_session.dart';
import 'package:sync/src/writer/spend/native_spend.dart';
import 'package:sync/src/writer/sync/prepared_bitcoin_sync.dart';
import 'package:sync/src/writer/sync/prepared_sync_pass.dart';
import 'package:sync/src/writer/sync/sync_pass.dart';
import 'package:sync/src/writer/writer_session.dart';
import 'package:sync/src/writer/writer_sync_operation.dart';
import 'package:sync/src/domain/wallet_revision.dart'
    show internalWalletRevisionNumbers;
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;

import '../support/connections.dart';
import '../support/electrum_fixture.dart';
import '../support/funding_reservations.dart';
import '../support/native_spend_fixture.dart';
import '../support/regtest_wallet.dart';

const _recipient = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

String _hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

void main() {
  late Directory dir;
  late BitcoinWalletDescriptor descriptor;
  late ElectrumFixture fixture;
  late FixtureConnections connections;
  late ElectrumSync electrumSync;
  late ForegroundStores stores;
  late SqliteFundingReservations funding;
  late Sync runtime;
  late _TestSpendSessions sessions;
  late _Transport transport;

  T ok<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => fail('Unexpected ${failure.logCode}'),
  };

  SyncFailure err<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok() => fail('Expected a failure'),
    Err(:final failure) => failure,
  };

  BitcoinWalletDescriptor testnetDescriptor() {
    final vector = regtestDescriptor();
    return BitcoinWalletDescriptor(
      key: WalletKey(
        id: 'published-vector:testnet',
        network: BitcoinNetwork.testnet,
      ),
      scriptType: vector.scriptType,
      origin: vector.origin,
      externalDescriptor: vector.externalDescriptor,
      internalDescriptor: vector.internalDescriptor,
    );
  }

  T onStore<T>(T Function(BdkWalletStoreDatasource store) body) {
    final store = BdkWalletStoreDatasource.load(
      nativeWalletStoragePath(dir.path, descriptor.key),
      descriptor,
    );
    try {
      return body(store);
    } finally {
      store.close();
    }
  }

  Set<Outpoint> listUnspent() => onStore(
    (store) => {
      for (final utxo in store.wallet.listUnspent())
        (txId: utxo.outpoint.txid.toString(), vout: utxo.outpoint.vout),
    },
  );

  bool hasTx(String txid) => onStore((store) {
    final id = bdk.Txid.fromString(hex: txid);
    try {
      return store.wallet.getTx(txid: id) != null;
    } finally {
      id.dispose();
    }
  });

  Future<WalletRevision> currentRevision() async =>
      ok(await stores.revisions.read(descriptor.key)).stamp;

  Future<void> seedWallet({String scenario = 'confirmed-coins'}) async {
    ok(await stores.writer.create(descriptor.key));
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
    fixture = await ElectrumFixture.start(scripts);
    addTearDown(fixture.close);
    await fixture.load(scenario, 1);
    connections = FixtureConnections([fixture.url]);
    final initialSync = foregroundSync(dir.path, connections);
    ok(await initialSync.execute(descriptor));
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('btc-broadcast-persist-');
    descriptor = testnetDescriptor();
    funding = SqliteFundingReservations('${dir.path}/funding.sqlite');
    sessions = _TestSpendSessions(VerifiedSpendSessions(dir.path));
    transport = _Transport();
    connections = FixtureConnections(const []);
    final catalog = SingleWalletCatalog(descriptor);
    final freezes = MemoryFreezeStore();
    final inputReservations = NoInputReservations();
    final reserved = NoReservedAddresses();

    stores = openForeground(
      documentsDirectory: dir.path,
      catalog: catalog,
      reservedAddresses: reserved,
      freezes: freezes,
      inputReservations: inputReservations,
      fundingReservations: funding,
      connections: connections,
      spendSessions: sessions,
      spendTransport: transport.send,
    );
    electrumSync = ElectrumSync(
      connections: FixtureConnections(const []),
      documentsDirectory: () async => dir.path,
      readRevision: stores.revisions.read,
    );
    runtime = openSync(
      catalog: catalog,
      reserved: reserved,
      inputReservations: inputReservations,
      fundingReservations: funding,
      deleteCatalogEntry: (_) async => const Ok(null),
      electrum: electrumSync,
      documentsDirectory: () async => dir.path,
      freezes: freezes,
      connections: connections,
    );
  });

  tearDown(() async {
    await runtime.close();
    await stores.close();
    funding.close();
    dir.deleteSync(recursive: true);
  });

  group('paying for another transaction', () {
    final parent = (txId: 'ab' * 32, vout: 3);
    BitcoinSpendRequest pay(
      List<int> fees, {
      int anchorSat = 0,
      Set<Outpoint> exclude = const {},
    }) => BitcoinSpendRequest.feeFor(
      SpendFeeAnchor(
        outpoint: parent,
        amountSat: anchorSat,
        feeSatByCoins: fees,
      ),
      exclude: exclude,
    );
    Future<Result<UnsignedSpend, SyncFailure>> build(
      BitcoinSpendRequest request,
    ) async =>
        stores.spend.build(descriptor.key, await currentRevision(), request);

    int satOf(Outpoint coin) => onStore(
      (store) => store.wallet
          .listUnspent()
          .singleWhere(
            (output) =>
                output.outpoint.txid.toString() == coin.txId &&
                output.outpoint.vout == coin.vout,
          )
          .txout
          .value
          .toSat(),
    );

    test('spends the smallest coin that is enough, and keeps the rest', () async {
      await seedWallet();
      final spend = ok(await build(pay([700, 900], anchorSat: 10)));
      final coin = spend.inputs.singleWhere((input) => input != parent);
      expect(spend.inputs, contains(parent));
      expect(satOf(coin), 30000);
      expect(spend.isToSelf, isTrue);

      final signed = SignedPsbt(signWithVector(spend.encoded));
      final transaction = ok(
        finalizeBitcoinPsbts(
          unsignedBase64: spend.encoded,
          signedBase64: signed.psbt,
        ),
      );
      expect(transaction.version, 3);
      expect(transaction.outputs.single.valueSat, 30000 + 10 - 700);

      // Once sent, the next one spends another coin: its change is unconfirmed.
      ok(await stores.spend.broadcast(spend.signed(signed)));
      final next = ok(await build(pay([700])));
      expect(satOf(next.inputs.singleWhere((i) => i != parent)), 50000);
    });

    test('spends several coins when none is enough, at their fee', () async {
      await seedWallet();
      final spend = ok(await build(pay([110000, 120000, 130000])));
      expect(spend.inputs, hasLength(3));
      expect(
        decodeBitcoinPsbt(spend.encoded).outputs.single.valueSat,
        100000 + 50000 - 120000,
      );
    });

    test('refuses protected and insufficient coins', () async {
      await seedWallet();
      final coins = listUnspent();
      final spare = coins.firstWhere((coin) => satOf(coin) == 100000);
      final spend = ok(
        await build(pay([700], exclude: coins.difference({spare}))),
      );
      expect(spend.inputs.toSet(), {parent, spare});
      expect(
        err(await build(pay([700], exclude: coins))),
        isA<SyncNoSpendableInputsFailure>(),
      );
      expect(
        err(await build(pay([200000, 210000]))),
        isA<SyncInsufficientFundsFailure>(),
      );
    });
  });

  test('1. No self-double-spend: next build skips spent inputs and sees change without sync', () async {
    await seedWallet();
    final key = descriptor.key;
    final beforeCoins = listUnspent();
    expect(beforeCoins, hasLength(3));

    final spendA = ok(
      await stores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 20000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    final signedA = signWithVector(spendA.encoded);
    final receiptA = ok(
      await stores.spend.broadcast(spendA.signed(SignedPsbt(signedA))),
    );
    expect(receiptA.durable, isTrue);
    expect(hasTx(receiptA.txid), isTrue);

    // Without any Electrum sync: spent inputs are gone and change output is unspent.
    final afterCoins = listUnspent();
    for (final spent in spendA.inputs) {
      expect(afterCoins, isNot(contains(spent)));
    }
    expect(afterCoins.any((c) => c.txId == receiptA.txid), isTrue);

    // Next build is admitted immediately and never selects spent inputs.
    ok(await stores.spend.check(key, await currentRevision()));
    final spendB = ok(
      await stores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 20000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    expect(spendB.inputs.toSet().intersection(spendA.inputs.toSet()), isEmpty);
  });

  test('2a. Immediate sync omitting broadcast tx preserves it within 300s grace window, then expiry evicts', () async {
    await seedWallet();
    final key = descriptor.key;
    final t0 = DateTime.now().toUtc();

    final spendA = ok(
      await stores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 20000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    final signedA = signWithVector(spendA.encoded);
    final receiptA = await withClock(
      Clock.fixed(t0),
      () async =>
          ok(await stores.spend.broadcast(spendA.signed(SignedPsbt(signedA)))),
    );
    expect(receiptA.durable, isTrue);
    expect(hasTx(receiptA.txid), isTrue);
    expect(ok(await runtime.protectObservedSpend(key, receiptA.txid)), isTrue);

    // Immediate sync where Electrum omits receiptA.
    await fixture.exposeBroadcasts(false);
    ok(await foregroundSync(dir.path, connections).execute(descriptor));

    // Preserved by 300s grace window.
    expect(hasTx(receiptA.txid), isTrue);
    for (final spent in spendA.inputs) {
      expect(listUnspent(), isNot(contains(spent)));
    }
    expect(ok(await runtime.protectObservedSpend(key, receiptA.txid)), isTrue);

    // Grace window expiry (>300s) evicts absent tx normally.
    final revisions = RevisionStoreDatasource.openExisting(
      revisionStorePath(dir.path),
    );
    addTearDown(revisions.close);
    final reader = SqliteWalletRevisionReader(revisions);
    addTearDown(reader.close);
    final session = WriterSession.app(
      documentsDirectory: dir.path,
      revisions: revisions,
      reader: reader,
      sessions: SdkWriteSessions(dir.path),
      catalog: SingleWalletCatalog(descriptor),
    );
    final port = ReceivePort();
    addTearDown(port.close);
    await withClock(
      Clock.fixed(t0.add(const Duration(seconds: 301))),
      () async {
        final syncParams = SyncParams(
          descriptor,
          dir.path,
          WalletConnection(
            url: fixture.url,
            timeout: const Duration(seconds: 5),
            retry: 0,
            stopGap: 20,
            validateDomain: false,
          ),
          false,
          (await currentRevision()).lifecycle,
          port.sendPort,
          false,
          true,
          false,
          1,
        );
        final pass = prepareBitcoinSync(syncParams, descriptor);
        try {
          ok(await pass.fetch());
          final op = _DirectPassOp(pass);
          ok(await session.sync(key, operation: op));
        } finally {
          pass.close();
        }
      },
    );
    expect(hasTx(receiptA.txid), isFalse);
    expect(ok(await runtime.protectObservedSpend(key, receiptA.txid)), isFalse);
    expect(
      revisions.protectedLocalBroadcasts(key, cutoffEpochSeconds: 0),
      isEmpty,
    );
  });

  test('2b. Immediate sync with a listed conflicting tx evicts protected local broadcast immediately', () async {
    await seedWallet();
    final key = descriptor.key;
    final selectedInput = listUnspent().first;

    // Build two conflicting transactions spending the same input.
    final spendA = ok(
      await stores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 15000)],
          fee: SpendFeeRate(500),
          selected: [selectedInput],
          selectedOnly: true,
        ),
      ),
    );
    final signedA = signWithVector(spendA.encoded);
    final spendC = ok(
      await stores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 16000)],
          fee: SpendFeeRate(600),
          selected: [selectedInput],
          selectedOnly: true,
        ),
      ),
    );
    final signedC = signWithVector(spendC.encoded);
    final bytesC = decodeBitcoinPsbt(signedC).bytes;

    // Broadcast A locally (within 300s grace window).
    final receiptA = ok(
      await stores.spend.broadcast(spendA.signed(SignedPsbt(signedA))),
    );
    expect(receiptA.durable, isTrue);
    expect(hasTx(receiptA.txid), isTrue);

    // Expose conflicting transaction C on Electrum without exposing A.
    await fixture.exposeBroadcasts(true);
    final client = bdk.ElectrumClient(
      url: fixture.url,
      socks5: null,
      timeout: 5,
      retry: 0,
      validateDomain: false,
    );
    final nativeC = bdk.Transaction(transactionBytes: bytesC);
    late String txidC;
    try {
      final id = client.transactionBroadcast(tx: nativeC);
      try {
        txidC = id.toString();
      } finally {
        id.dispose();
      }
    } finally {
      nativeC.dispose();
      client.dispose();
    }
    expect(txidC, isNot(receiptA.txid));

    // Sync sees conflict C in `listed` -> evicts A immediately despite grace window.
    ok(await foregroundSync(dir.path, connections).execute(descriptor));
    expect(hasTx(receiptA.txid), isFalse);
    expect(hasTx(txidC), isTrue);
    expect(ok(await runtime.protectObservedSpend(key, receiptA.txid)), isFalse);
    expect(ok(await runtime.protectObservedSpend(key, txidC)), isTrue);
  });

  test('3. Same-second RBF: B becomes canonical, A removed from local_broadcasts, bump(A) fails, bump(B) targets B', () async {
    await seedWallet();
    final key = descriptor.key;
    final fixedTime = DateTime.utc(2026, 8, 1, 10, 0, 0);
    final selectedInput = listUnspent().first;

    await withClock(Clock.fixed(fixedTime), () async {
      final spendA = ok(
        await stores.spend.build(
          key,
          await currentRevision(),
          BitcoinSpendRequest(
            recipients: [SpendRecipient(_recipient, amountSat: 15000)],
            fee: SpendFeeRate(500),
            selected: [selectedInput],
            selectedOnly: true,
          ),
        ),
      );
      final signedA = signWithVector(spendA.encoded);
      final receiptA = ok(
        await stores.spend.broadcast(spendA.signed(SignedPsbt(signedA))),
      );
      expect(receiptA.durable, isTrue);

      // Immediately bump A -> B within the exact same integer second.
      final unsignedB = ok(
        await stores.spend.bump(
          key,
          await currentRevision(),
          BumpFeeRequest(txid: receiptA.txid, fee: SpendFeeRate(2000)),
        ),
      );
      expect(unsignedB.replacing, receiptA.txid);
      final signedB = signWithVector(unsignedB.encoded);
      final receiptB = ok(
        await stores.spend.broadcast(unsignedB.signed(SignedPsbt(signedB))),
      );
      expect(receiptB.durable, isTrue);
      expect(receiptB.txid, isNot(receiptA.txid));

      // B is canonical in BDK; A is displaced.
      expect(hasTx(receiptB.txid), isTrue);
      expect(hasTx(receiptA.txid), isFalse);

      final revisions = RevisionStoreDatasource.openExisting(
        revisionStorePath(dir.path),
      );
      addTearDown(revisions.close);
      expect(revisions.protectedLocalBroadcasts(key, cutoffEpochSeconds: 0), {
        receiptB.txid,
      });

      // Bump A fails; bump B targets B.
      expect(
        err(
          await stores.spend.bump(
            key,
            await currentRevision(),
            BumpFeeRequest(txid: receiptA.txid, fee: SpendFeeRate(4000)),
          ),
        ),
        isA<SyncOriginalSignaturesFailure>(),
      );
      final unsignedC = ok(
        await stores.spend.bump(
          key,
          await currentRevision(),
          BumpFeeRequest(txid: receiptB.txid, fee: SpendFeeRate(4000)),
        ),
      );
      expect(unsignedC.replacing, receiptB.txid);
    });
  });

  test('4. Post-broadcast persistence failure sets needsSync, falls back to _unpersistedBroadcasts, and clears on sync', () async {
    await seedWallet();
    final key = descriptor.key;

    // Part A: persist() throws after _send succeeds -> durable: false, intent == null, needsSync == true.
    final spendA = ok(
      await stores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 15000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    final signedA = signWithVector(spendA.encoded);
    transport.during = () {
      transport.during = null;
      sessions.failNextPersist = true;
    };
    final receiptA = ok(
      await stores.spend.broadcast(spendA.signed(SignedPsbt(signedA))),
    );
    expect(receiptA.durable, isFalse);

    final revisions = RevisionStoreDatasource.openExisting(
      revisionStorePath(dir.path),
    );
    addTearDown(revisions.close);
    final afterFail = revisions.record(key);
    if (afterFail == null) {
      fail('Expected revision record after failed persist');
    }
    expect(afterFail.intent, isNull);
    expect(afterFail.needsSync, isTrue);
    expect(
      revisions.protectedLocalBroadcasts(key, cutoffEpochSeconds: 0),
      contains(receiptA.txid),
    );
    // hasTransaction (protectObservedSpend) refuses when needsSync == true.
    expect(ok(await runtime.protectObservedSpend(key, receiptA.txid)), isFalse);

    // Next check/build/bump/funding/broadcast are all blocked with needsSync: true.
    for (final failure in [
      err(await stores.spend.check(key, await currentRevision())),
      err(
        await stores.spend.build(
          key,
          await currentRevision(),
          BitcoinSpendRequest(
            recipients: [SpendRecipient(_recipient, amountSat: 10000)],
            fee: SpendFeeRate(500),
          ),
        ),
      ),
      err(
        await stores.spend.prepareFunding(
          key,
          await currentRevision(),
          BitcoinSpendRequest(
            recipients: [SpendRecipient(_recipient, amountSat: 10000)],
            fee: SpendFeeRate(500),
            owner: SpendOwner(protocol: 'ark', session: 's1'),
          ),
          context: 'ctx',
        ),
      ),
      err(await stores.spend.broadcast(spendA.signed(SignedPsbt(signedA)))),
    ]) {
      expect(
        failure,
        isA<SyncSpendBlockedFailure>().having(
          (f) => f.needsSync,
          'needsSync',
          isTrue,
        ),
      );
    }

    // Targeted sync must never clear needsSync.
    ok(
      await foregroundSync(dir.path, connections).execute(
        descriptor,
        targets: [SyncTransactionTarget(txid: receiptA.txid)],
      ),
    );
    expect(revisions.record(key)?.needsSync, isTrue);
    expect(
      err(await stores.spend.check(key, await currentRevision())),
      isA<SyncSpendBlockedFailure>(),
    );

    // Whole-wallet sync omitting receiptA within the 300s grace window also keeps needsSync == true.
    await fixture.exposeBroadcasts(false);
    ok(await foregroundSync(dir.path, connections).execute(descriptor));
    expect(revisions.record(key)?.needsSync, isTrue);
    expect(
      err(await stores.spend.check(key, await currentRevision())),
      isA<SyncSpendBlockedFailure>(),
    );

    // Once Electrum lists receiptA, whole-wallet sync settles needsSync and unblocks spends.
    await fixture.exposeBroadcasts(true);
    final relayClient = bdk.ElectrumClient(
      url: fixture.url,
      socks5: null,
      timeout: 5,
      retry: 0,
      validateDomain: false,
    );
    final relayTx = bdk.Transaction(
      transactionBytes: decodeBitcoinPsbt(signedA).bytes,
    );
    try {
      relayClient.transactionBroadcast(tx: relayTx).dispose();
    } finally {
      relayTx.dispose();
      relayClient.dispose();
    }
    ok(await foregroundSync(dir.path, connections).execute(descriptor));
    expect(revisions.record(key)?.needsSync, isFalse);
    expect(
      revisions.protectedLocalBroadcasts(key, cutoffEpochSeconds: 0),
      isEmpty,
    );
    ok(await stores.spend.check(key, await currentRevision()));

    // Part B: markNeedsSync ALSO fails -> _unpersistedBroadcasts blocks until whole-wallet sync settles.
    final db = sqlite3.open(revisionStorePath(dir.path));
    addTearDown(db.close);
    db.execute(
      'CREATE TRIGGER fail_needs_sync BEFORE UPDATE OF needs_sync ON revisions '
      "WHEN NEW.needs_sync = 1 BEGIN SELECT RAISE(ABORT, 'needs_sync failed'); END",
    );
    final spendB = ok(
      await stores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 15000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    final signedB = signWithVector(spendB.encoded);
    transport.during = () {
      transport.during = null;
      sessions.failNextPersist = true;
    };
    final receiptB = ok(
      await stores.spend.broadcast(spendB.signed(SignedPsbt(signedB))),
    );
    expect(receiptB.durable, isFalse);
    db.execute('DROP TRIGGER fail_needs_sync');
    expect(revisions.record(key)?.needsSync, isFalse);
    // WriteIntent.broadcast remains intact on disk when both finish and markNeedsSync fail.
    expect(revisions.record(key)?.intent, WriteIntent.broadcast);

    expect(
      err(await stores.spend.check(key, await currentRevision())),
      isA<SyncSpendBlockedFailure>().having(
        (f) => f.needsSync,
        'needsSync',
        isTrue,
      ),
    );

    // Whole-wallet sync via WriterSession once Electrum lists receiptB settles _unpersistedBroadcasts.
    final relayClientB = bdk.ElectrumClient(
      url: fixture.url,
      socks5: null,
      timeout: 5,
      retry: 0,
      validateDomain: false,
    );
    final relayTxB = bdk.Transaction(
      transactionBytes: decodeBitcoinPsbt(signedB).bytes,
    );
    try {
      relayClientB.transactionBroadcast(tx: relayTxB).dispose();
    } finally {
      relayTxB.dispose();
      relayClientB.dispose();
    }
    final reader = SqliteWalletRevisionReader(revisions);
    addTearDown(reader.close);
    final session = WriterSession.app(
      documentsDirectory: dir.path,
      revisions: revisions,
      reader: reader,
      sessions: SdkWriteSessions(dir.path),
      catalog: SingleWalletCatalog(descriptor),
      onSyncSettled: stores.spend.clearUnpersistedBroadcast,
    );
    final port = ReceivePort();
    addTearDown(port.close);
    final pass = prepareBitcoinSync(
      SyncParams(
        descriptor,
        dir.path,
        WalletConnection(
          url: fixture.url,
          timeout: const Duration(seconds: 5),
          retry: 0,
          stopGap: 20,
          validateDomain: false,
        ),
        false,
        (await currentRevision()).lifecycle,
        port.sendPort,
        false,
        true,
        false,
        1,
      ),
      descriptor,
    );
    try {
      ok(await pass.fetch());
      ok(await session.sync(key, operation: _DirectPassOp(pass)));
    } finally {
      pass.close();
    }
    ok(await stores.spend.check(key, await currentRevision()));
  });

  test('5. Detached sync detects concurrent broadcast via WalletRevision without BitcoinSyncBasis', () async {
    await seedWallet();
    final key = descriptor.key;
    final revisions = RevisionStoreDatasource.openExisting(
      revisionStorePath(dir.path),
    );
    addTearDown(revisions.close);
    final reader = SqliteWalletRevisionReader(revisions);
    addTearDown(reader.close);
    final session = WriterSession.app(
      documentsDirectory: dir.path,
      revisions: revisions,
      reader: reader,
      sessions: SdkWriteSessions(dir.path),
      catalog: SingleWalletCatalog(descriptor),
    );

    final before = ok(await stores.revisions.read(key)).stamp;
    final port = ReceivePort();
    addTearDown(port.close);
    final pass = prepareBitcoinSync(
      SyncParams(
        descriptor,
        dir.path,
        WalletConnection(
          url: fixture.url,
          timeout: const Duration(seconds: 5),
          retry: 0,
          stopGap: 20,
          validateDomain: false,
        ),
        false,
        before.lifecycle,
        port.sendPort,
        false,
        true,
        false,
        1,
      ),
      descriptor,
    );
    try {
      ok(await pass.fetch());
      // Concurrent broadcast advances WalletRevision while fetch ran detached.
      final spend = ok(
        await stores.spend.build(
          key,
          before,
          BitcoinSpendRequest(
            recipients: [SpendRecipient(_recipient, amountSat: 15000)],
            fee: SpendFeeRate(500),
          ),
        ),
      );
      ok(
        await stores.spend.broadcast(
          spend.signed(SignedPsbt(signWithVector(spend.encoded))),
        ),
      );
      final afterBroadcast = ok(await stores.revisions.read(key)).stamp;
      expect(
        internalWalletRevisionNumbers(afterBroadcast).revision,
        greaterThan(internalWalletRevisionNumbers(before).revision),
      );

      var executed = false;
      final verdict = await session.commitDetached(
        key,
        expectedRevision: before,
        reconcile: true,
        operation: _ProbeDetachedOp(() => executed = true),
      );
      expect(verdict, isA<DetachedSyncRefetchAllowed>());
      expect(executed, isFalse);
    } finally {
      pass.close();
    }
  });

  test('6. protectObservedSpend returns true only when canonical in BDK under lock', () async {
    await seedWallet();
    final key = descriptor.key;

    final spend = ok(
      await stores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 15000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    final receipt = ok(
      await stores.spend.broadcast(
        spend.signed(SignedPsbt(signWithVector(spend.encoded))),
      ),
    );
    expect(ok(await runtime.protectObservedSpend(key, receipt.txid)), isTrue);
    expect(ok(await runtime.protectObservedSpend(key, '0' * 64)), isFalse);

    // Evict in BDK -> protectObservedSpend returns false.
    onStore((store) {
      final id = bdk.Txid.fromString(hex: receipt.txid);
      try {
        store.wallet.applyEvictedTxs(
          evictedTxs: [bdk.EvictedTx(txid: id, evictedAt: 0x7fffffff)],
        );
        store.persist();
      } finally {
        id.dispose();
      }
    });
    expect(ok(await runtime.protectObservedSpend(key, receipt.txid)), isFalse);
  });

  test('7. Interrupted WriteIntent.broadcast reconciliation sets needsSync and blocks spends until whole-wallet sync settles', () async {
    await seedWallet();
    final key = descriptor.key;
    final revisions = RevisionStoreDatasource.openExisting(
      revisionStorePath(dir.path),
    );
    addTearDown(revisions.close);

    final spend = ok(
      await stores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 15000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    final signed = signWithVector(spend.encoded);
    final decoded = decodeBitcoinPsbt(signed);
    final nowEpochSeconds =
        DateTime.now().toUtc().millisecondsSinceEpoch ~/
        Duration.millisecondsPerSecond;

    // Simulate a crash mid-broadcast after beginBroadcast().
    revisions.beginBroadcast(key, decoded.txid, nowEpochSeconds);
    expect(revisions.record(key)?.intent, WriteIntent.broadcast);
    expect(revisions.protectedLocalBroadcasts(key, cutoffEpochSeconds: 0), {
      decoded.txid,
    });

    // Health check blocks while the interrupted broadcast intent is pending.
    expect(
      err(await stores.spend.check(key, await currentRevision())),
      isA<SyncSpendBlockedFailure>(),
    );

    // Reconciling via build runs _reconcile, sets needsSync = true, and blocks.
    final failure = err(
      await stores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 15000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    expect(
      failure,
      isA<SyncSpendBlockedFailure>().having(
        (f) => f.needsSync,
        'needsSync',
        isTrue,
      ),
    );
    final reconciled = revisions.record(key);
    expect(reconciled?.intent, isNull);
    expect(reconciled?.needsSync, isTrue);
    expect(
      err(await stores.spend.check(key, await currentRevision())),
      isA<SyncSpendBlockedFailure>().having(
        (f) => f.needsSync,
        'needsSync',
        isTrue,
      ),
    );

    // Whole-wallet sync omitting txid within grace window keeps needsSync == true.
    await fixture.exposeBroadcasts(false);
    ok(await foregroundSync(dir.path, connections).execute(descriptor));
    expect(revisions.record(key)?.needsSync, isTrue);
    expect(
      err(await stores.spend.check(key, await currentRevision())),
      isA<SyncSpendBlockedFailure>().having(
        (f) => f.needsSync,
        'needsSync',
        isTrue,
      ),
    );

    // Once Electrum lists txid, whole-wallet sync clears needsSync and unblocks spends.
    await fixture.exposeBroadcasts(true);
    final relayClient = bdk.ElectrumClient(
      url: fixture.url,
      socks5: null,
      timeout: 5,
      retry: 0,
      validateDomain: false,
    );
    final relayTx = bdk.Transaction(transactionBytes: decoded.bytes);
    try {
      relayClient.transactionBroadcast(tx: relayTx).dispose();
    } finally {
      relayTx.dispose();
      relayClient.dispose();
    }
    ok(await foregroundSync(dir.path, connections).execute(descriptor));
    expect(revisions.record(key)?.needsSync, isFalse);
    expect(
      revisions.protectedLocalBroadcasts(key, cutoffEpochSeconds: 0),
      isEmpty,
    );
    ok(await stores.spend.check(key, await currentRevision()));
  });

  test('8. Fixed-clock same-second conflict eviction for RBF (now + 1) and restored protected tx (startTime + 1)', () async {
    await seedWallet();
    final key = descriptor.key;
    final fixedTime = DateTime.utc(2026, 8, 1, 12, 0, 0);
    final selectedInput = listUnspent().first;
    final revisions = RevisionStoreDatasource.openExisting(
      revisionStorePath(dir.path),
    );
    addTearDown(revisions.close);
    final reader = SqliteWalletRevisionReader(revisions);
    addTearDown(reader.close);
    final session = WriterSession.app(
      documentsDirectory: dir.path,
      revisions: revisions,
      reader: reader,
      sessions: SdkWriteSessions(dir.path),
      catalog: SingleWalletCatalog(descriptor),
    );
    final port = ReceivePort();
    addTearDown(port.close);

    Future<void> runFixedClockSync() async {
      final syncParams = SyncParams(
        descriptor,
        dir.path,
        WalletConnection(
          url: fixture.url,
          timeout: const Duration(seconds: 5),
          retry: 0,
          stopGap: 20,
          validateDomain: false,
        ),
        false,
        (await currentRevision()).lifecycle,
        port.sendPort,
        false,
        true,
        false,
        1,
      );
      final pass = prepareBitcoinSync(syncParams, descriptor);
      try {
        ok(await pass.fetch());
        ok(await session.sync(key, operation: _DirectPassOp(pass)));
      } finally {
        pass.close();
      }
    }

    await withClock(Clock.fixed(fixedTime), () async {
      // Part A: Broadcast A (lastSeen = T), sync omitting A (restored with lastSeen = T + 1),
      // then sync with listed conflict C in the SAME integer second T -> A evicted immediately.
      final spendA = ok(
        await stores.spend.build(
          key,
          await currentRevision(),
          BitcoinSpendRequest(
            recipients: [SpendRecipient(_recipient, amountSat: 15000)],
            fee: SpendFeeRate(500),
            selected: [selectedInput],
            selectedOnly: true,
          ),
        ),
      );
      final signedA = signWithVector(spendA.encoded);
      final spendC = ok(
        await stores.spend.build(
          key,
          await currentRevision(),
          BitcoinSpendRequest(
            recipients: [SpendRecipient(_recipient, amountSat: 16000)],
            fee: SpendFeeRate(600),
            selected: [selectedInput],
            selectedOnly: true,
          ),
        ),
      );
      final bytesC = decodeBitcoinPsbt(signWithVector(spendC.encoded)).bytes;

      final receiptA = ok(
        await stores.spend.broadcast(spendA.signed(SignedPsbt(signedA))),
      );
      expect(receiptA.durable, isTrue);

      await fixture.exposeBroadcasts(false);
      await runFixedClockSync();
      expect(hasTx(receiptA.txid), isTrue);

      await fixture.exposeBroadcasts(true);
      final clientC = bdk.ElectrumClient(
        url: fixture.url,
        socks5: null,
        timeout: 5,
        retry: 0,
        validateDomain: false,
      );
      final nativeC = bdk.Transaction(transactionBytes: bytesC);
      late String txidC;
      try {
        final id = clientC.transactionBroadcast(tx: nativeC);
        try {
          txidC = id.toString();
        } finally {
          id.dispose();
        }
      } finally {
        nativeC.dispose();
        clientC.dispose();
      }
      await runFixedClockSync();
      expect(hasTx(receiptA.txid), isFalse);
      expect(hasTx(txidC), isTrue);

      // Part B: Bump C -> B within the same second (lastSeen = now + 1), while Electrum
      // still holds C (already in bdk_txs, non-canonical) -> same-second sync evicts B.
      final unsignedB = ok(
        await stores.spend.bump(
          key,
          await currentRevision(),
          BumpFeeRequest(txid: txidC, fee: SpendFeeRate(2500)),
        ),
      );
      final signedB = signWithVector(unsignedB.encoded);
      final receiptB = ok(
        await stores.spend.broadcast(unsignedB.signed(SignedPsbt(signedB))),
      );
      expect(receiptB.durable, isTrue);
      expect(hasTx(receiptB.txid), isTrue);
      expect(hasTx(txidC), isFalse);

      await runFixedClockSync();
      expect(hasTx(receiptB.txid), isFalse);
      expect(hasTx(txidC), isTrue);
    });
  });

  test('9. onBroadcastAccepted throwing Exception still returns durable SpendReceipt', () async {
    await seedWallet();
    final key = descriptor.key;
    final throwingCatalog = SingleWalletCatalog(descriptor);
    final throwingStores = openForeground(
      documentsDirectory: dir.path,
      catalog: throwingCatalog,
      reservedAddresses: NoReservedAddresses(),
      freezes: MemoryFreezeStore(),
      inputReservations: NoInputReservations(),
      fundingReservations: funding,
      connections: connections,
      spendSessions: sessions,
      spendTransport: transport.send,
      onBroadcastAccepted: (_) =>
          throw const FormatException('listener failed'),
    );
    addTearDown(throwingStores.close);

    final spend = ok(
      await throwingStores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 15000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    final receipt = ok(
      await throwingStores.spend.broadcast(
        spend.signed(SignedPsbt(signWithVector(spend.encoded))),
      ),
    );
    expect(receipt.durable, isTrue);
    expect(hasTx(receipt.txid), isTrue);
  });

  test('10. SyncOutcomeUnknownFailure keeps needsSync and unpersisted local_broadcast while definite refusal cancels cleanly', () async {
    await seedWallet();
    final key = descriptor.key;
    final revisions = RevisionStoreDatasource.openExisting(
      revisionStorePath(dir.path),
    );
    addTearDown(revisions.close);

    // Definite non-broadcast failure calls cancelBroadcast and removes local_broadcasts.
    final spendDefinite = ok(
      await stores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 15000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    final signedDefinite = signWithVector(spendDefinite.encoded);
    transport.reply = const Err(SyncConnectionFailure());
    expect(
      err(
        await stores.spend.broadcast(
          spendDefinite.signed(SignedPsbt(signedDefinite)),
        ),
      ),
      isA<SyncConnectionFailure>(),
    );
    transport.reply = null;
    expect(revisions.record(key)?.needsSync, isFalse);
    expect(revisions.record(key)?.intent, isNull);
    expect(
      revisions.protectedLocalBroadcasts(key, cutoffEpochSeconds: 0),
      isEmpty,
    );
    ok(await stores.spend.check(key, await currentRevision()));

    // Ambiguous SyncOutcomeUnknownFailure keeps (txid, persisted: false) and sets needsSync = true.
    final signedUnknown = signWithVector(spendDefinite.encoded);
    final decodedUnknown = decodeBitcoinPsbt(signedUnknown);
    transport.reply = const Err(SyncOutcomeUnknownFailure());
    expect(
      err(
        await stores.spend.broadcast(
          spendDefinite.signed(SignedPsbt(signedUnknown)),
        ),
      ),
      isA<SyncOutcomeUnknownFailure>(),
    );
    transport.reply = null;
    final afterUnknown = revisions.record(key);
    expect(afterUnknown?.intent, isNull);
    expect(afterUnknown?.needsSync, isTrue);
    expect(revisions.protectedLocalBroadcasts(key, cutoffEpochSeconds: 0), {
      decodedUnknown.txid,
    });
    expect(
      err(await stores.spend.check(key, await currentRevision())),
      isA<SyncSpendBlockedFailure>().having(
        (f) => f.needsSync,
        'needsSync',
        isTrue,
      ),
    );

    // Whole-wallet sync omitting txid keeps needsSync == true; observing it settles.
    await fixture.exposeBroadcasts(false);
    ok(await foregroundSync(dir.path, connections).execute(descriptor));
    expect(revisions.record(key)?.needsSync, isTrue);

    await fixture.exposeBroadcasts(true);
    final relayClient = bdk.ElectrumClient(
      url: fixture.url,
      socks5: null,
      timeout: 5,
      retry: 0,
      validateDomain: false,
    );
    final relayTx = bdk.Transaction(transactionBytes: decodedUnknown.bytes);
    try {
      relayClient.transactionBroadcast(tx: relayTx).dispose();
    } finally {
      relayTx.dispose();
      relayClient.dispose();
    }
    ok(await foregroundSync(dir.path, connections).execute(descriptor));
    expect(revisions.record(key)?.needsSync, isFalse);
    expect(
      revisions.protectedLocalBroadcasts(key, cutoffEpochSeconds: 0),
      isEmpty,
    );
    ok(await stores.spend.check(key, await currentRevision()));
  });

  test('11. markNeedsSync atomically clears WriteIntent.broadcast, sets needsSync, and advances revision', () async {
    await seedWallet();
    final key = descriptor.key;
    final revisions = RevisionStoreDatasource.openExisting(
      revisionStorePath(dir.path),
    );
    addTearDown(revisions.close);

    final spend = ok(
      await stores.spend.build(
        key,
        await currentRevision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 15000)],
          fee: SpendFeeRate(500),
        ),
      ),
    );
    final signed = signWithVector(spend.encoded);
    final decoded = decodeBitcoinPsbt(signed);
    final before = revisions.record(key);
    if (before == null) {
      fail('Expected revision record before markNeedsSync test');
    }
    final beforeRev = internalWalletRevisionNumbers(before.state.stamp)
        .revision;

    // Make finish(needsSync: true) fail on initialized_schema while allowing markNeedsSync's UPDATE.
    final db = sqlite3.open(revisionStorePath(dir.path));
    addTearDown(db.close);
    db.execute(
      'CREATE TRIGGER fail_finish_broadcast BEFORE UPDATE OF initialized_schema ON revisions '
      "WHEN OLD.intent = 'broadcast' AND NEW.needs_sync = 1 BEGIN SELECT RAISE(ABORT, 'finish failed'); END",
    );
    transport.during = () {
      transport.during = null;
      sessions.failNextPersist = true;
    };
    final receipt = ok(
      await stores.spend.broadcast(spend.signed(SignedPsbt(signed))),
    );
    db.execute('DROP TRIGGER fail_finish_broadcast');
    expect(receipt.durable, isFalse);
    expect(receipt.txid, decoded.txid);

    final after = revisions.record(key);
    if (after == null) fail('Expected revision record after broadcast');
    expect(after.intent, isNull);
    expect(after.state.lifecycle, WalletLifecycle.active);
    expect(after.needsSync, isTrue);
    expect(
      internalWalletRevisionNumbers(after.state.stamp).revision,
      beforeRev + 1,
    );
    expect(revisions.protectedLocalBroadcasts(key, cutoffEpochSeconds: 0), {
      decoded.txid,
    });
  });
}

final class _TestSpendSessions implements NativeSpendSessions {
  final NativeSpendSessions _inner;
  bool failNextPersist = false;

  _TestSpendSessions(this._inner);

  @override
  Future<NativeBitcoinSpend> bitcoin(
    BitcoinWalletDescriptor descriptor,
  ) async => _TestBitcoinSpend(await _inner.bitcoin(descriptor), this);

  @override
  Future<NativeLiquidSpend> liquid(LiquidWalletDescriptor descriptor) =>
      _inner.liquid(descriptor);

  @override
  List<Outpoint> psetInputs(String pset) => _inner.psetInputs(pset);

  @override
  Future<Result<LiquidNetwork, SyncFailure>> liquidAddressNetwork(
    String address,
  ) => _inner.liquidAddressNetwork(address);
}

final class _TestBitcoinSpend implements NativeBitcoinSpend {
  final NativeBitcoinSpend _inner;
  final _TestSpendSessions _owner;

  _TestBitcoinSpend(this._inner, this._owner);

  @override
  Set<Outpoint> unspent() => _inner.unspent();
  @override
  List<Outpoint>? transactionInputs(String txid) =>
      _inner.transactionInputs(txid);
  @override
  BuiltTransaction build(BitcoinSpendRequest request, Set<Outpoint> excluded) =>
      _inner.build(request, excluded);
  @override
  BuiltTransaction bumpFee(String txid, SpendFeeRate fee) =>
      _inner.bumpFee(txid, fee);
  @override
  bool paysAsRequested(String psbt, BitcoinSpendRequest request) =>
      _inner.paysAsRequested(psbt, request);
  @override
  bool keepsPayees(String psbt, String txid) => _inner.keepsPayees(psbt, txid);
  @override
  Future<SignatureCheck> originalSignatures(String txid) =>
      _inner.originalSignatures(txid);
  @override
  String annotate(String psbt) => _inner.annotate(psbt);
  @override
  void applyUnconfirmedTx(
    Uint8List transactionBytes, {
    required int lastSeenEpochSeconds,
  }) => _inner.applyUnconfirmedTx(
    transactionBytes,
    lastSeenEpochSeconds: lastSeenEpochSeconds,
  );
  @override
  int? unconfirmedLastSeen(String txid) => _inner.unconfirmedLastSeen(txid);
  @override
  bool hasTx(String txid) => _inner.hasTx(txid);
  @override
  Set<Outpoint> lockedOutpoints() => _inner.lockedOutpoints();
  @override
  Set<Outpoint> ownedOutputs() => _inner.ownedOutputs();
  @override
  void lock(Outpoint outpoint) => _inner.lock(outpoint);
  @override
  void unlock(Outpoint outpoint) => _inner.unlock(outpoint);

  @override
  bool persist() {
    if (_owner.failNextPersist) {
      _owner.failNextPersist = false;
      throw const FormatException('injected persist failure');
    }
    return _inner.persist();
  }

  @override
  bool hasUnconfirmedTx(String txid) => _inner.hasUnconfirmedTx(txid);
  @override
  bool ownsScripts(List<Uint8List> scripts) => _inner.ownsScripts(scripts);
  @override
  List<BitcoinTransaction> confirmedTransactions() =>
      _inner.confirmedTransactions();
  @override
  OwnershipIndex ownershipIndex(WalletRevision revision) =>
      _inner.ownershipIndex(revision);

  @override
  void close() => _inner.close();
}

final class _DirectPassOp
    implements WriterSyncOperation, WriterSyncLocalBroadcasts {
  final PreparedSyncPass pass;
  Set<String> _protected = const {};
  Set<String>? _listed;
  Set<String> _conflicts = const {};

  _DirectPassOp(this.pass);

  @override
  bool get coversFullWallet => pass.coversFullWallet;

  @override
  void setProtectedLocalBroadcasts(Set<String> txids) => _protected = txids;

  @override
  Set<String>? get observedListedTxids => _listed;

  @override
  Set<String> get observedConflictTxids => _conflicts;

  @override
  Future<Result<void, SyncFailure>> execute(
    PublicWalletDescriptor descriptor, {
    required int? issuedReceiveIndex,
  }) async {
    final outcome = await pass.commit(
      descriptor,
      issuedReceiveIndex,
      markMutation: () {},
      reportChanges: (_) {},
      protectedLocalBroadcasts: _protected,
      reportListedTxids: (listed) => _listed = listed,
      reportConflictTxids: (conflicts) => _conflicts = conflicts,
    );
    return outcome.result.map((_) {});
  }
}

final class _ProbeDetachedOp implements WriterDetachedSyncOperation {
  final void Function() _onExecute;
  _ProbeDetachedOp(this._onExecute);

  @override
  bool get rejectedFetchedUpdate => false;

  @override
  Future<Result<void, SyncFailure>> execute(
    PublicWalletDescriptor descriptor, {
    required int? issuedReceiveIndex,
  }) async {
    _onExecute();
    return const Ok(null);
  }
}

final class _Transport {
  final sent = <SignedTransaction>[];
  void Function()? during;
  Result<String, SyncFailure>? reply;

  Future<Result<String, SyncFailure>> send(
    SignedTransaction transaction,
    Network network,
  ) async {
    sent.add(transaction);
    during?.call();
    if (reply case final fixed?) return fixed;
    return switch (transaction) {
      SignedBitcoinTransaction(:final bytes) => Ok(
        decodeBitcoinTransaction(bytes).txid,
      ),
      SignedPsbt(:final psbt) => Ok(decodeBitcoinPsbt(psbt).txid),
      _ => const Err(SyncInvalidTransactionFailure()),
    };
  }
}
