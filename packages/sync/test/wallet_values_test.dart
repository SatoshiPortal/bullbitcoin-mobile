import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart' show WalletCatalogueSignal;
import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/sqlite_wallet_revision_reader.dart';
import 'package:sync/src/data/wallet_projections.dart';
import 'package:sync/src/public/sync.dart' show walletOver;
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;
import 'package:sync/src/data/freeze_authority.dart';
import 'package:sync/write.dart' show committedCoins, committedOwnership;

import '../../secrets/test/support/open_inventory.dart';

void main() {
  final key = WalletKey(id: 'values', network: BitcoinNetwork.testnet);
  late _Revisions revisions;
  late _Source source;
  late WalletProjections projections;

  setUp(() {
    revisions = _Revisions(key);
    source = _Source()..revisions = revisions;
    projections = WalletProjections(
      freezes: FreezeAuthority(MemoryFreezeStore()),
      revisions: revisions,
      changes: revisions.changes.stream,
      source: source,
    );
  });
  tearDown(() => projections.close());

  Wallet wallet([int generation = 0]) =>
      walletOver(projections, key, generation);

  test(
    'nothing is published before a load; unavailable is never zero',
    () async {
      final handle = wallet();
      expect(handle.balances.now.status, ValueStatus.notLoaded);
      source.failure = const SyncBusyFailure();
      expect(await handle.load(), isA<Err<WalletRevision, SyncFailure>>());
      final balances = handle.balances.now;
      expect(balances.status, ValueStatus.unavailable);
      expect(balances.failure, isA<SyncBusyFailure>());
      expect(balances.data, isNull);
    },
  );

  test('a failed load leaves the same published values in place', () async {
    final handle = wallet();
    await loaded(handle);
    final before = handle.balances.now;
    final publication = handle.snapshot;
    final maps = source.maps;

    // The caller learns that rebuilding failed; readers keep the old data.
    source.failure = const SyncStorageFailure();
    expect(
      await handle.load(),
      isA<Err<WalletRevision, SyncFailure>>().having(
        (err) => err.failure,
        'failure',
        isA<SyncStorageFailure>(),
      ),
    );
    final balances = handle.balances.now;
    expect(balances.status, ValueStatus.ready);
    expect(balances.data, same(before.data));
    expect(handle.history.now.status, ValueStatus.ready);
    expect(handle.addresses.book.now.status, ValueStatus.ready);
    expect(handle.snapshot, same(publication));

    // Nothing changed at the revision: no failure starts a retry of its own.
    await pump();
    await pump();
    expect(source.maps, maps);
    expect(handle.balances.now.status, ValueStatus.ready);
  });

  test('every now read without an await sees one revision', () async {
    final handle = wallet();
    await loaded(handle);
    final seen = <(WalletRevision?, WalletRevision?, WalletRevision?)>[];
    // Whenever a watcher runs, the three values come from one snapshot.
    final subscription = handle.balances.stream.listen((_) {
      seen.add((
        handle.balances.now.revision,
        handle.coins.all.now.revision,
        handle.history.now.revision,
      ));
    });
    await pump();
    revisions.commit(balance: 5, coins: 1);
    await loaded(handle);
    await pump();
    await subscription.cancel();
    expect(seen, hasLength(2));
    for (final (balances, coins, transactions) in seen) {
      expect(coins, balances);
      expect(transactions, balances);
    }
    expect(seen.last.$1?.revision, 1);
    expect(handle.coins.all.now.data, hasLength(1));
  });

  test('address usage counts each paying transaction once', () {
    const address = 'first-address';
    const spentAddress = 'spent-address';
    final usage = addressUsage(
      transactions: ChainTransactionList([
        BitcoinTransaction(
          txid: 'received',
          feeSat: 12,
          vsize: 140,
          confirmationTime: null,
          inputs: [],
          outputs: [
            for (final (index, destination) in [
              (0, address),
              (1, address),
              (2, spentAddress),
            ])
              BitcoinOutput(
                vout: index,
                valueSat: BigInt.from(20),
                scriptPubkey: Uint8List(0),
                address: destination,
                isOwn: true,
                isChange: false,
              ),
          ],
          sentSat: 0,
          receivedSat: 60,
          isExplicitlyRbf: false,
        ),
      ]),
      utxos: [
        BitcoinCoin(
          outpoint: (txId: 'received', vout: 0),
          amountSat: BigInt.from(20),
          scriptPubkey: Uint8List(0),
          address: address,
          keychain: Keychain.external,
          confirmations: 1,
          frozen: true,
        ),
      ].map(NativeUtxo.fromCoin),
    );

    expect(usage.fold((usage) => usage, (_) => null), {
      address: (balanceSat: BigInt.from(20), transactionCount: 1),
      spentAddress: (balanceSat: BigInt.zero, transactionCount: 1),
    });
  });

  test(
    'address usage groups Liquid outputs and coins by confidential address',
    () {
      const standard = 'standard';
      const confidential = 'confidential';
      const outpoint = (txId: 'liquid-funding', vout: 0);
      final amount = BigInt.from(42);
      final usage = addressUsage(
        transactions: ChainTransactionList([
          LiquidTransaction(
            txid: outpoint.txId,
            feeSat: 12,
            vsize: 140,
            confirmationTime: null,
            kind: 'incoming',
            policyBalanceSat: amount.toInt(),
            unblindedUrl: '',
            inputs: [],
            outputs: [
              LiquidTxOut(
                outpoint: outpoint,
                valueSat: amount,
                scriptPubkey: '',
                standardAddress: standard,
                confidentialAddress: confidential,
                isPolicyAsset: true,
              ),
            ],
          ),
        ]),
        utxos: [
          LiquidCoin(
            outpoint: outpoint,
            amountSat: amount,
            scriptPubkey: '',
            standardAddress: standard,
            confidentialAddress: confidential,
            blockHeight: null,
          ),
        ].map(NativeUtxo.fromCoin),
      );

      expect(usage.fold((usage) => usage, (_) => null), {
        confidential: (balanceSat: amount, transactionCount: 1),
      });
    },
  );

  test(
    'address usage preserves the failure for an unknown transaction fee',
    () {
      expect(
        addressUsage(
          transactions: ChainTransactionList([
            BitcoinTransaction(
              txid: 'unknown-fee',
              feeSat: null,
              vsize: 140,
              confirmationTime: null,
              inputs: [],
              outputs: [],
              sentSat: 0,
              receivedSat: 0,
              isExplicitlyRbf: false,
            ),
          ]),
          utxos: const [],
        ).fold((_) => null, (failure) => failure),
        isA<SyncNeedsRepairFailure>(),
      );
    },
  );

  test('a revision is mapped once for every consumer', () async {
    final first = wallet();
    final second = wallet();
    final events = [
      first.balances.stream.listen((_) {}),
      second.coins.all.stream.listen((_) {}),
      first.addresses.book.stream.listen((_) {}),
    ];
    await loaded(first);
    await loaded(second);
    await loaded(first);
    expect(source.maps, 1);
    revisions.commit(balance: 2);
    await loaded(second);
    expect(source.maps, 2);
    for (final subscription in events) {
      await subscription.cancel();
    }
  });

  test('stream access is cold and replays the value at listen time', () async {
    final handle = wallet();
    final balances = handle.balances;
    final stream = balances.stream;
    expect(stream.isBroadcast, isFalse);
    await pump();
    expect(source.maps, 0);
    await loaded(handle);
    expect((await stream.first).status, ValueStatus.ready);
    expect(() => stream.listen((_) {}), throwsStateError);
    expect((await balances.stream.first).revision, balances.now.revision);
    expect(source.maps, 1);
  });

  test('stream emits the current value, then distinct changes only', () async {
    final handle = wallet();
    final balances = <WalletBalances>[];
    final coins = <WalletCoins>[];
    final a = handle.balances.stream.listen(balances.add);
    final b = handle.coins.all.stream.listen(coins.add);
    await pump();
    expect(balances.single.status, ValueStatus.notLoaded);
    await loaded(handle);
    // Same balance, new coins: only coins emit.
    revisions.commit(balance: 0, coins: 2);
    await loaded(handle);
    await pump();
    expect(handle.balances.now.revision, revisions.state.stamp);
    expect(balances, hasLength(2));
    // Same data, now stale: a staleness change is never suppressed.
    revisions.commit(balance: 0, coins: 2, stale: true);
    await loaded(handle);
    await pump();
    expect(balances.map((value) => value.status), [
      ValueStatus.notLoaded,
      ValueStatus.ready,
      ValueStatus.stale,
    ]);
    expect(coins.map((value) => value.data?.length), [null, 0, 2, 2]);
    expect(coins.last.status, ValueStatus.stale);
    await a.cancel();
    await b.cancel();
  });

  test('a commit read in this isolate republishes without a load', () async {
    final handle = wallet();
    await loaded(handle);
    final values = <WalletBalances>[];
    final subscription = handle.balances.stream.listen(values.add);
    await pump();
    // A worker committed; the foreground's revision read emits the change.
    revisions.commit(balance: 7);
    revisions.changes.add(revisions.state);
    await pump();
    await pump();
    expect(values.last.data?.totalSat, BigInt.from(7));
    await subscription.cancel();
  });

  test('a handle never follows a delete or a re-import', () async {
    final old = wallet();
    await loaded(old);
    final publication = old.snapshot;
    final snapshots = <WalletSnapshot?>[];
    final observer = old.snapshots.listen(snapshots.add);
    addTearDown(observer.cancel);
    revisions.delete();
    revisions.changes.add(revisions.state);
    await pump();
    expect(old.balances.now.failure, isA<SyncNotFoundFailure>());
    expect(old.snapshot, isNull);
    revisions.reimport();
    final fresh = wallet(1);
    expect(await fresh.load(), isA<Ok<WalletRevision, SyncFailure>>());
    expect(fresh.balances.now.status, ValueStatus.ready);
    expect(old.balances.now.status, ValueStatus.unavailable);
    expect(old.balances.now.failure, isA<SyncNotFoundFailure>());
    expect(await old.load(), isA<Err<WalletRevision, SyncFailure>>());
    expect(fresh.snapshot, isNotNull);
    expect(old.snapshot, isNull);
    expect(snapshots, [publication, null]);
  });

  test(
    'Bitcoin raw facts and ownership do not depend on the partition',
    () async {
      final handle = wallet();
      revisions.commit(balance: 20, coins: 1);
      await loaded(handle);
      final publication = handle.snapshot;
      if (publication == null) fail('Expected Bitcoin snapshot');
      final script = Uint8List.fromList([1, 2]);
      final output = publication.utxos.single as BitcoinUtxo;
      expect(output.outpoint, (txId: 'coin', vout: 0));
      expect(output.amountSat, BigInt.one);
      expect(output.scriptPubkey, script);
      expect(output.address, 'addr-external-0');
      expect(output.keychain, Keychain.external);
      expect(output.confirmations, 2);
      expect(() => output.scriptPubkey[0] = 3, throwsUnsupportedError);
      expect(publication.ownsScript(script), isTrue);
      expect(publication.ownsScript(Uint8List(0)), isFalse);
      expect(publication.ownsOutpoint((txId: 'spent', vout: 0)), isTrue);
      expect(publication.ownsOutpoint((txId: 'foreign', vout: 0)), isFalse);
    },
  );

  test(
    'protocol queries refuse a revision older than the committed one',
    () async {
      final handle = wallet();
      expect(
        await committedOwnership(handle),
        isA<Ok<OwnershipIndex, SyncFailure>>(),
      );
      revisions.commit(balance: 1);
      source.lagging = true;
      expect(
        await committedOwnership(handle),
        isA<Err<OwnershipIndex, SyncFailure>>().having(
          (err) => err.failure,
          'failure',
          isA<SyncBusyFailure>(),
        ),
      );
      expect(await committedCoins(handle), isA<Err<CoinList, SyncFailure>>());
      source.lagging = false;
      final index = await committedOwnership(handle);
      expect(index, isA<Ok<OwnershipIndex, SyncFailure>>());
      final ownership = (index as Ok<OwnershipIndex, SyncFailure>).value;
      expect(ownership.ownsScript(Uint8List.fromList([1, 2])), isTrue);
      expect(ownership.ownsOutpoint((txId: 'spent', vout: 0)), isTrue);
      expect(ownership.ownsScript(Uint8List.fromList([9])), isFalse);
    },
  );

  test('an address beyond the book is derived on request', () async {
    final handle = wallet();
    await loaded(handle);
    final at = handle.addresses.at(40);
    expect(at.now.status, ValueStatus.notLoaded);
    expect(
      await at.stream.firstWhere((value) => value.status == ValueStatus.ready),
      isA<WalletAddressAt>().having(
        (value) => value.data?.address,
        'address',
        'addr-external-40',
      ),
    );
    expect(handle.addresses.at(0).now.data?.address, 'addr-external-0');
  });

  test('close publishes closed, ends streams and refuses commands', () async {
    final handle = wallet();
    await loaded(handle);
    final before = handle.snapshot;
    final snapshots = handle.snapshots.toList();
    final values = <WalletBalances>[];
    final done = Completer<void>();
    handle.balances.stream.listen(values.add, onDone: done.complete);
    await pump();
    await projections.close();
    await done.future;
    expect(await snapshots, [before, null]);
    expect(await handle.snapshots.toList(), [null]);
    expect(values.last.status, ValueStatus.closed);
    expect(handle.balances.now.status, ValueStatus.closed);
    expect(
      await handle.load(),
      isA<Err<WalletRevision, SyncFailure>>().having(
        (err) => err.failure,
        'failure',
        isA<SyncClosedFailure>(),
      ),
    );
    expect(await handle.balances.stream.toList(), [
      isA<WalletBalances>().having(
        (v) => v.status,
        'status',
        ValueStatus.closed,
      ),
    ]);
  });

  // The display contract of a pending sync: every ordinary value keeps the
  // snapshot this isolate last published, at that snapshot's own revision, while
  // exact queries stay busy. The fixture captures a live catalogue stamp, so
  // the warm snapshot is catalogue-valid, and commits real revision metadata, so
  // the pending write carries the intent a durable `WriteIntent` records. This
  // is a projection-level proof, not evidence of a native writer lease.
  group('a pending sync keeps the last published snapshot', () {
    late _PendingWriteFixture fixture;

    setUpAll(TestWidgetsFlutterBinding.ensureInitialized);

    setUp(() async {
      final directory = Directory.systemTemp.createTempSync('sync-catalogue-');
      final opened = await openFreshInventory(directory);
      addTearDown(() async {
        await opened.inventory.close();
        await opened.admission.close();
        directory.deleteSync(recursive: true);
      });
      final signal = opened.inventory.walletCatalogue;
      if (signal.capture() == null) {
        throw StateError('Expected a live catalogue stamp');
      }
      fixture = _PendingWriteFixture.open(
        signal: signal,
        catalog: _UnreadCatalog(),
      );
      addTearDown(fixture.close);
    });

    test('an ordinary load returns the funded snapshot at its own revision', () async {
      final handle = fixture.wallet;
      final revision = fixture.stamp;
      await fixture.fund();
      final balances = handle.balances.now;
      final history = handle.history.now;
      final book = handle.addresses.book.now;
      final publication = handle.snapshot;
      expect(balances.status, ValueStatus.ready);
      expect(balances.data?.totalSat, BigInt.from(54321));
      expect(history.data, hasLength(1));
      expect(history.data?.single.txid, 'funding-tx');
      expect(book.data?.receive.single.address, 'addr-external-0');
      final maps = fixture.source.maps;

      fixture.beginSync();
      expect(handle.snapshot, same(publication));
      expect(fixture.admitSyncFrame(revision), isTrue);
      fixture.source.busy = true;

      final loaded = await handle.load();
      expect(loaded, isA<Ok<WalletRevision, SyncFailure>>());
      expect((loaded as Ok<WalletRevision, SyncFailure>).value, revision);

      final afterBalances = handle.balances.now;
      final afterHistory = handle.history.now;
      final afterBook = handle.addresses.book.now;
      // A held writer makes the published snapshot stale, never newer and never
      // zero: the data and its own revision survive, the freshness does not.
      expect(afterBalances.status, ValueStatus.stale);
      expect(afterBalances.revision, revision);
      expect(afterBalances.data, balances.data);
      expect(afterHistory.status, ValueStatus.stale);
      expect(afterHistory.revision, revision);
      expect(afterHistory.data, history.data);
      expect(afterBook.status, ValueStatus.stale);
      expect(afterBook.revision, revision);
      expect(afterBook.data, book.data);
      final afterAddress = handle.addresses.at(0).now;
      expect(afterAddress.status, ValueStatus.stale);
      expect(afterAddress.revision, revision);
      expect(afterAddress.data?.address, 'addr-external-0');
      // No snapshot was mapped for the busy answer.
      expect(fixture.source.maps, maps);
    });

    test('an exact query stays busy and keeps the snapshot', () async {
      final handle = fixture.wallet;
      final revision = fixture.stamp;
      await fixture.fund();
      fixture.beginSync();
      expect(fixture.admitSyncFrame(revision), isTrue);
      fixture.source.busy = true;

      expect(
        await committedOwnership(handle),
        isA<Err<OwnershipIndex, SyncFailure>>().having(
          (err) => err.failure,
          'failure',
          isA<SyncBusyFailure>(),
        ),
      );
      expect(handle.balances.now.status, ValueStatus.stale);
      expect(handle.balances.now.revision, revision);
      expect(handle.balances.now.data?.totalSat, BigInt.from(54321));
      expect(handle.history.now.status, ValueStatus.stale);
      expect(handle.addresses.book.now.status, ValueStatus.stale);
    });

    test(
      'another pending write keeps display, without admitting a load',
      () async {
        final handle = fixture.wallet;
        final revision = fixture.stamp;
        await fixture.fund();
        final before = handle.balances.now;
        fixture.store.begin(fixture.key, WriteIntent.receive, candidate: 4);
        expect(fixture.admitSyncFrame(revision), isFalse);
        fixture.source.busy = true;

        final loaded = await handle.load();
        expect(
          loaded,
          isA<Err<WalletRevision, SyncFailure>>().having(
            (err) => err.failure,
            'failure',
            isA<SyncBusyFailure>(),
          ),
        );
        final balances = handle.balances.now;
        expect(balances.status, ValueStatus.stale);
        expect(balances.data, same(before.data));
        expect(handle.history.now.status, ValueStatus.stale);
        expect(handle.addresses.book.now.status, ValueStatus.stale);
      },
    );

    test(
      'a cached snapshot is not loadable once its stamp becomes repair',
      () async {
        final handle = fixture.wallet;
        final revision = fixture.stamp;
        await fixture.fund();
        final before = handle.balances.now;
        fixture.beginSync();
        expect(fixture.admitSyncFrame(revision), isTrue);

        // The reader serves its warm cache: the same mapped data, stale and
        // never admitted. Between the initial witness and publication, the
        // pending sync escalates to repair at the same stamp.
        fixture.source.cachedOnly = true;
        fixture.repairBeforeSettlement();

        final loaded = await handle.load();
        expect(
          loaded,
          isA<Err<WalletRevision, SyncFailure>>().having(
            (err) => err.failure,
            'failure',
            isA<SyncBusyFailure>(),
          ),
        );
        // The transition kept the stamp; only the intent made it ineligible.
        expect(fixture.store.record(fixture.key)?.state.stamp, revision);
        expect(fixture.admitSyncFrame(revision), isFalse);
        final balances = handle.balances.now;
        expect(balances.status, ValueStatus.stale);
        expect(balances.data, same(before.data));
        expect(handle.history.now.status, ValueStatus.stale);
        expect(handle.addresses.book.now.status, ValueStatus.stale);
      },
    );
  });
}

Future<void> pump() => Future<void>.delayed(Duration.zero);

Future<void> loaded(Wallet wallet) async =>
    expect(await wallet.load(), isA<Ok<WalletRevision, SyncFailure>>());

final class _Revisions implements WalletRevisionReaderPort {
  final WalletKey key;
  final changes = StreamController<WalletRevisionState>.broadcast();
  late WalletRevisionState state;
  int balance = 0;
  int coins = 0;

  _Revisions(this.key) {
    state = _state(0, 0);
  }

  WalletRevisionState _state(
    int generation,
    int revision, {
    WalletLifecycle lifecycle = WalletLifecycle.active,
    bool stale = false,
  }) => WalletRevisionState(
    stamp: WalletRevision(key: key, generation: generation, revision: revision),
    lifecycle: lifecycle,
    initializedSchema: 1,
    syncFailed: stale,
  );

  void commit({int balance = 0, int coins = 0, bool stale = false}) {
    this.balance = balance;
    this.coins = coins;
    state = _state(
      state.stamp.generation,
      state.stamp.revision + 1,
      stale: stale,
    );
  }

  void delete() => state = _state(
    state.stamp.generation,
    state.stamp.revision + 1,
    lifecycle: WalletLifecycle.deleted,
  );

  void reimport() => state = _state(state.stamp.generation + 1, 0);

  @override
  Future<Result<WalletRevisionState, SyncFailure>> read(WalletKey key) async =>
      Ok(state);

  @override
  Stream<WalletRevisionState> watch(WalletKey key) => changes.stream;

  Future<void> close() => changes.close();
}

/// Maps the fake revision into a snapshot; counts actual mappings.
final class _Source implements SnapshotSource {
  late _Revisions revisions;
  SyncFailure? failure;
  bool lagging = false;
  int maps = 0;
  MappedWalletSnapshot? _lagged;

  @override
  Future<Result<LoadedSnapshot, SyncFailure>> load(
    WalletKey key,
    MappedWalletSnapshot? current,
  ) async {
    final failure = this.failure;
    if (failure != null) return Err(failure);
    final lagged = _lagged;
    // A lagging reader serves its cache, which is never admitted.
    if (lagging && lagged != null) {
      return Ok((snapshot: lagged, admitted: false));
    }
    final state = _states.state;
    if (current != null && current.revision == state.stamp) {
      return Ok((
        snapshot: current.stale == state.syncFailed
            ? current
            : MappedWalletSnapshot(current.data, stale: state.syncFailed),
        admitted: true,
      ));
    }
    maps++;
    final snapshot = MappedWalletSnapshot(
      WalletSnapshotData(
        revision: state.stamp,
        balances: Balances(
          confirmedSat: BigInt.from(_states.balance),
          immatureSat: BigInt.zero,
          trustedPendingSat: BigInt.zero,
          untrustedPendingSat: BigInt.zero,
          spendableSat: BigInt.from(_states.balance),
          totalSat: BigInt.from(_states.balance),
        ),
        coins: CoinList([
          for (var i = 0; i < _states.coins; i++)
            BitcoinCoin(
              outpoint: (txId: 'coin', vout: i),
              amountSat: BigInt.one,
              scriptPubkey: Uint8List.fromList([1, 2]),
              address: 'addr-external-0',
              keychain: Keychain.external,
              confirmations: 2,
            ),
        ]),
        transactions: ChainTransactionList(const []),
        addresses: AddressBook(
          receiveIndex: 0,
          changeIndex: -1,
          receive: [_address(Keychain.external, 0)],
          change: const [],
        ),
        ownership: OwnershipIndex(
          revision: state.stamp,
          scripts: [
            Uint8List.fromList([1, 2]),
          ],
          outpoints: [(txId: 'spent', vout: 0)],
        ),
      ),
      stale: state.syncFailed,
    );
    _lagged = snapshot;
    return Ok((snapshot: snapshot, admitted: true));
  }

  @override
  Future<Result<DerivedAddress, SyncFailure>> derive(
    WalletKey key,
    Keychain keychain,
    int index,
  ) async => Ok(_address(keychain, index));

  _Revisions get _states => revisions;

  static DerivedAddress _address(Keychain keychain, int index) =>
      DerivedAddress(
        keychain: keychain,
        index: index,
        address: 'addr-${keychain.name}-$index',
      );
}

/// A wallet committed in a real revision store, framed by a source that answers
/// a held wallet the two ways the snapshot reader does: busy, with a cold
/// hydration cache and no cached snapshot, and its warm cache at the same
/// revision, stale and never admitted. A live catalogue signal keeps the warm
/// snapshot catalogue-valid. The persisted [WriteIntent] is the only metadata that
/// tells a sync apart from another pending write; the fixture records it with
/// `begin`, which alone does not prove a native writer lease.
///
/// [admitSyncFrame] models the internal synchronous admission dependency of
/// [WalletProjections], including its full-stamp and intent checks.
final class _PendingWriteFixture {
  final WalletKey key;
  final Directory directory;
  final RevisionStoreDatasource store;
  final _PendingWriteRevisions revisions;
  final _PendingWriteSource source;
  final WalletProjections projections;
  final Wallet wallet;
  final WalletRevision stamp;

  _PendingWriteFixture._(
    this.key,
    this.directory,
    this.store,
    this.revisions,
    this.source,
    this.projections,
    this.wallet,
    this.stamp,
  );

  factory _PendingWriteFixture.open({
    required WalletCatalogueSignal signal,
    required WalletCatalogPort catalog,
  }) {
    final key = WalletKey(id: 'pending-sync', network: BitcoinNetwork.testnet);
    final directory = Directory.systemTemp.createTempSync(
      'sync-pending-write-',
    );
    final store = RevisionStoreDatasource.openForeground(
      '${directory.path}/revisions.sqlite',
    );
    try {
      store.begin(key, WriteIntent.create);
      final stamp = store
          .finish(
            key,
            initializedDescriptor: BitcoinWalletDescriptor(
              key: key,
              scriptType: ScriptType.bip84,
              origin: key.id,
              externalDescriptor: 'wpkh(public/0/*)',
              internalDescriptor: 'wpkh(public/1/*)',
            ),
          )
          .stamp;
      final revisions = _PendingWriteRevisions(
        SqliteWalletRevisionReader(store),
      );
      final source = _PendingWriteSource(stamp);
      late final _PendingWriteFixture fixture;
      final projections = WalletProjections(
        freezes: FreezeAuthority(MemoryFreezeStore()),
        revisions: revisions,
        changes: revisions.changes,
        source: source,
        catalogueSignal: signal,
        admitSyncFrame: (revision) => fixture.admitSyncFrame(revision),
        bindCatalogue: (_) => catalog,
      );
      fixture = _PendingWriteFixture._(
        key,
        directory,
        store,
        revisions,
        source,
        projections,
        walletOver(projections, key, stamp.generation),
        stamp,
      );
      return fixture;
    } on Object {
      store.close();
      directory.deleteSync(recursive: true);
      rethrow;
    }
  }

  /// A worker takes the wallet for a sync at the committed stamp.
  void beginSync() {
    revisions.resetReads();
    store.begin(key, WriteIntent.sync);
  }

  /// Escalates the pending sync to repair after the load's initial witness,
  /// while it settles its publication at the unchanged stamp.
  void repairBeforeSettlement() {
    revisions.beforeSecondRead = () => store.requireRepair(key);
  }

  /// Whether a sync holds the wallet at exactly [revision]. Reads the committed
  /// record, so it answers for the snapshot's full stamp (key, generation,
  /// revision), never a generation alone, and the same stamp stops qualifying
  /// as soon as the intent becomes repair.
  bool admitSyncFrame(WalletRevision revision) {
    final record = store.record(key);
    return record != null &&
        record.intent == WriteIntent.sync &&
        record.state.lifecycle == WalletLifecycle.pendingWrite &&
        record.state.stamp == revision;
  }

  /// Publishes the funded snapshot once, through an ordinary load.
  Future<void> fund() async {
    expect(await wallet.load(), isA<Ok<WalletRevision, SyncFailure>>());
  }

  Future<void> close() async {
    await projections.close();
    await revisions.close();
    store.close();
    directory.deleteSync(recursive: true);
  }
}

/// Delegates durable revision reads and can change the writer's intent between
/// the load's initial witness and its final publication check.
final class _PendingWriteRevisions implements WalletRevisionReaderPort {
  final SqliteWalletRevisionReader _inner;
  void Function()? beforeSecondRead;
  int _reads = 0;

  _PendingWriteRevisions(this._inner);

  Stream<WalletRevisionState> get changes => _inner.changes;

  void resetReads() {
    _reads = 0;
    beforeSecondRead = null;
  }

  @override
  Future<Result<WalletRevisionState, SyncFailure>> read(WalletKey key) async {
    final result = await _inner.read(key);
    _reads++;
    if (_reads == 2) {
      final hook = beforeSecondRead;
      beforeSecondRead = null;
      hook?.call();
    }
    return result;
  }

  @override
  Stream<WalletRevisionState> watch(WalletKey key) => _inner.watch(key);

  Future<void> close() => _inner.close();
}

/// The fixture's bound catalogue. No snapshot is mapped through it, so nothing
/// reads it; it answers empty rather than throwing if a slice does.
final class _UnreadCatalog implements WalletCatalogPort {
  @override
  Future<Result<List<PublicWalletDescriptor>, SyncFailure>> list() async =>
      const Ok([]);

  @override
  Future<Result<PublicWalletDescriptor, SyncFailure>> find(
    WalletKey key,
  ) async => const Err(SyncNotFoundFailure());
}

/// Maps one funded snapshot per fixture and answers as the reader does while a
/// writer holds the wallet: busy with a cold cache, or its warm cache with the
/// same mapped data, stale and never admitted.
final class _PendingWriteSource implements SnapshotSource {
  final WalletRevision _revision;
  bool busy = false;
  bool cachedOnly = false;
  int maps = 0;
  WalletSnapshotData? _mapped;

  _PendingWriteSource(this._revision);

  @override
  Future<Result<LoadedSnapshot, SyncFailure>> load(
    WalletKey key,
    MappedWalletSnapshot? current,
  ) async {
    if (cachedOnly) {
      final data = _mapped;
      if (data == null) return const Err(SyncBusyFailure());
      return Ok((
        snapshot: MappedWalletSnapshot(data, stale: true),
        admitted: false,
      ));
    }
    if (busy) return const Err(SyncBusyFailure());
    final existing = current;
    if (existing != null && existing.revision == _revision) {
      _mapped = existing.data;
      return Ok((snapshot: existing, admitted: true));
    }
    final snapshot = _snapshot(_revision);
    _mapped = snapshot.data;
    maps++;
    return Ok((snapshot: snapshot, admitted: true));
  }

  @override
  Future<Result<DerivedAddress, SyncFailure>> derive(
    WalletKey key,
    Keychain keychain,
    int index,
  ) async => Ok(
    DerivedAddress(
      keychain: keychain,
      index: index,
      address: 'addr-${keychain.name}-$index',
    ),
  );

  static MappedWalletSnapshot _snapshot(WalletRevision revision) =>
      MappedWalletSnapshot(
        WalletSnapshotData(
          revision: revision,
          balances: Balances(
            confirmedSat: BigInt.from(54321),
            immatureSat: BigInt.zero,
            trustedPendingSat: BigInt.zero,
            untrustedPendingSat: BigInt.zero,
            spendableSat: BigInt.from(54321),
            totalSat: BigInt.from(54321),
          ),
          coins: CoinList(const []),
          transactions: ChainTransactionList([_transaction()]),
          addresses: AddressBook(
            receiveIndex: 0,
            changeIndex: -1,
            receive: const [
              DerivedAddress(
                keychain: Keychain.external,
                index: 0,
                address: 'addr-external-0',
              ),
            ],
            change: const [],
          ),
          ownership: OwnershipIndex(
            revision: revision,
            scripts: [
              Uint8List.fromList([1, 2]),
            ],
            outpoints: const [],
          ),
        ),
        stale: false,
      );

  static BitcoinTransaction _transaction() => BitcoinTransaction(
    txid: 'funding-tx',
    feeSat: 140,
    vsize: 140,
    confirmationTime: 1700000000,
    inputs: const [],
    outputs: [
      BitcoinOutput(
        vout: 0,
        valueSat: BigInt.from(54321),
        scriptPubkey: Uint8List(0),
        address: 'addr-external-0',
        isOwn: true,
        isChange: false,
      ),
    ],
    sentSat: 0,
    receivedSat: 54321,
    isExplicitlyRbf: false,
  );
}
