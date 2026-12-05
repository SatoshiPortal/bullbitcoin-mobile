import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/inventory.dart';
import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/freeze_authority.dart';
import 'package:sync/src/data/sqlite_wallet_revision_reader.dart';
import 'package:sync/src/data/wallet_projections.dart';
import 'package:sync/src/public/sync.dart' show walletOver;
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;
import 'package:sync/write.dart' show committedOwnership;

import '../../secrets/test/support/open_inventory.dart';

/// The coordination these tests pin is the one between a writer's outcome and
/// the snapshot a reader may publish, so the fixture stays at the projection
/// boundary: a real revision store, the real reader that publishes what it
/// finds, and a snapshot source that answers like the native one. No native
/// writer is claimed or started; a durable `WriteIntent` is the only metadata
/// that says a sync took the wallet.
void main() {
  late _Fixture fixture;

  setUp(() {
    fixture = _Fixture.open();
    addTearDown(fixture.close);
  });

  test('a background same-stamp sync resolution refreshes an in-flight '
      'fallback without a worker refresh request', () async {
    final key = fixture.key;
    final wallet = fixture.wallet;
    await fixture.fund();
    final stamp = fixture.stampOf(key);
    final balances = wallet.balances.now;
    final history = wallet.history.now;
    final book = wallet.addresses.book.now;
    expect(balances.status, ValueStatus.ready);
    final loads = fixture.source.loads(key);
    final maps = fixture.source.maps(key);

    final ready = Completer<WalletBalances>();
    var sawStale = false;
    final subscription = wallet.balances.stream.listen((value) {
      if (value.status == ValueStatus.stale) sawStale = true;
      if (sawStale && value.status == ValueStatus.ready && !ready.isCompleted) {
        ready.complete(value);
      }
    });
    addTearDown(subscription.cancel);
    fixture.source.holdNext(key);
    try {
      await fixture.resolveSyncDuringLoad();
      final held = wallet.balances.now;
      expect(held.status, ValueStatus.stale);
      expect(held.revision, stamp);
      expect(held.data, same(balances.data));
      final record = fixture.store.record(key);
      expect(record?.intent, isNull);
      expect(record?.state.lifecycle, WalletLifecycle.active);
      expect(record?.state.stamp, stamp);
      expect(record?.state.syncFailed, isFalse);

      // The revision stream saw the resolution before fallback publication.
      // Without a foreground worker return, the load must ask the source itself.
      await fixture.source.suspended(key).timeout(const Duration(seconds: 2));
      expect(fixture.source.loads(key), loads + 1);
      expect(wallet.balances.now.status, ValueStatus.stale);
      expect(ready.isCompleted, isFalse);
    } finally {
      fixture.source.release(key);
    }

    final restored = await ready.future.timeout(const Duration(seconds: 2));
    expect(restored.revision, stamp);
    expect(
      identical(restored.data, balances.data),
      isTrue,
      reason: 'the same mapped data is republished, never remapped',
    );
    expect(wallet.history.now.status, ValueStatus.ready);
    expect(identical(wallet.history.now.data, history.data), isTrue);
    expect(wallet.addresses.book.now.status, ValueStatus.ready);
    expect(identical(wallet.addresses.book.now.data, book.data), isTrue);
    expect(wallet.addresses.at(0).now.status, ValueStatus.ready);
    expect(
      fixture.source.loads(key),
      loads + 1,
      reason: 'the refresh reads the committed revision through the source',
    );
    expect(
      fixture.source.maps(key),
      maps,
      reason: 'a revision is mapped at most once',
    );
  });

  test('a sync starting after source admission makes the held snapshot stale '
      'and refuses exact ownership', () async {
    final key = fixture.key;
    final wallet = fixture.wallet;
    await fixture.fund();
    final before = wallet.balances.now;
    final loads = fixture.source.loads(key);
    fixture.revisions.beforeSecondRead(key, () {
      fixture.store.begin(key, WriteIntent.sync);
    });

    expect(
      await committedOwnership(wallet),
      isA<Err<OwnershipIndex, SyncFailure>>().having(
        (error) => error.failure,
        'failure',
        isA<SyncBusyFailure>(),
      ),
    );
    expect(fixture.source.loads(key), loads + 1);
    expect(fixture.store.record(key)?.intent, WriteIntent.sync);
    final held = wallet.balances.now;
    expect(held.status, ValueStatus.stale);
    expect(held.revision, before.revision);
    expect(held.data, same(before.data));
    expect(fixture.source.maps(key), 1);
  });

  test('an active stamp whose source answers busy or fails cannot restore ready, '
      'and never destroys the held snapshot', () async {
    final key = fixture.key;
    final wallet = fixture.wallet;
    await fixture.fund();
    final stamp = fixture.stampOf(key);
    final data = wallet.balances.now.data;
    await fixture.prepareStaleForExplicitRefresh();
    expect(wallet.balances.now.status, ValueStatus.stale);
    final loads = fixture.source.loads(key);

    // A busy admission is not evidence about the commit: metadata says
    // active and healthy, yet the snapshot may not be promoted without a read.
    fixture.source.failure = const SyncBusyFailure();
    await _requestFrameRefresh(fixture.projections, key);
    final refused = wallet.balances.now;
    expect(refused.status, ValueStatus.stale);
    expect(refused.revision, stamp);
    expect(identical(refused.data, data), isTrue);
    expect(
      identical(fixture.projections.snapshotOf(key)?.balances, data),
      isTrue,
    );
    expect(fixture.source.loads(key), loads + 1);

    fixture.source.failure = const SyncStorageFailure();
    await _requestFrameRefresh(fixture.projections, key);
    expect(wallet.balances.now.status, ValueStatus.stale);
    expect(wallet.balances.now.revision, stamp);
    expect(identical(wallet.balances.now.data, data), isTrue);
    expect(fixture.projections.snapshotOf(key), isNotNull);
    expect(fixture.source.loads(key), loads + 2);

    // A refused refresh must leave the snapshot recoverable: the next read
    // restores the very same data.
    fixture.source.failure = null;
    await _requestFrameRefresh(fixture.projections, key);
    expect(wallet.balances.now.status, ValueStatus.ready);
    expect(identical(wallet.balances.now.data, data), isTrue);
    expect(fixture.source.maps(key), 1);
  });

  test(
    'an explicit rebuild failure does not destroy the last publication',
    () async {
      await fixture.fund();
      final wallet = fixture.wallet;
      final before = wallet.balances.now;
      fixture.source.failure = const SyncStorageFailure();
      expect(await wallet.load(), isA<Err<WalletRevision, SyncFailure>>());
      expect(wallet.balances.now.data, same(before.data));
      expect(wallet.balances.now.revision, before.revision);
    },
  );

  test(
    'concurrent refreshes for one wallet are a leading and one trailing run, '
    'and another wallet still progresses',
    () async {
      final key = fixture.key;
      final sibling = fixture.sibling;

      await fixture.fund();
      await fixture.fund(sibling);
      await fixture.prepareStaleForExplicitRefresh();
      await fixture.prepareStaleForExplicitRefresh(sibling);
      expect(fixture.wallet.balances.now.status, ValueStatus.stale);
      expect(fixture.walletOf(sibling).balances.now.status, ValueStatus.stale);
      final loads = fixture.source.loads(key);

      fixture.source.holdNext(key);
      final leading = _requestFrameRefresh(fixture.projections, key);
      await fixture.source.suspended(key).timeout(const Duration(seconds: 5));
      final trailing = [
        _requestFrameRefresh(fixture.projections, key),
        _requestFrameRefresh(fixture.projections, key),
      ];
      expect(fixture.source.loads(key), loads + 1);

      // The queue is per wallet: another wallet's request is not behind the
      // suspended one, so its values settle while this one is still held.
      await _requestFrameRefresh(fixture.projections, sibling);
      expect(fixture.walletOf(sibling).balances.now.status, ValueStatus.ready);
      expect(fixture.wallet.balances.now.status, ValueStatus.stale);
      expect(fixture.source.loads(key), loads + 1);

      fixture.source.release(key);
      await Future.wait([leading, ...trailing]);
      expect(fixture.wallet.balances.now.status, ValueStatus.ready);
      expect(
        fixture.source.loads(key),
        lessThanOrEqualTo(loads + 2),
        reason: 'three requests run at most a leading and one trailing reload',
      );
      expect(fixture.source.maps(key), 1);
    },
  );

  test('a refresh whose snapshot already matches the committed state asks the '
      'source for nothing', () async {
    final key = fixture.key;
    await fixture.fund();
    final snapshot = fixture.projections.snapshotOf(key);
    expect(snapshot, isNotNull);
    final loads = fixture.source.loads(key);

    await _requestFrameRefresh(fixture.projections, key);

    expect(fixture.source.loads(key), loads);
    expect(
      identical(fixture.projections.snapshotOf(key), snapshot),
      isTrue,
      reason: 'a matching snapshot is not republished',
    );
    expect(fixture.wallet.balances.now.status, ValueStatus.ready);
  });

  test(
    'a sync that failed at the same stamp publishes stale through the source '
    'and is not reloaded again',
    () async {
      final key = fixture.key;
      final wallet = fixture.wallet;
      await fixture.fund();
      final stamp = fixture.stampOf(key);
      final data = wallet.balances.now.data;

      fixture.failSync();
      // The first load publishes the failed state, which schedules a reload of
      // its own. The second load is queued after that reload, so awaiting both
      // leaves the slot quiet before the refresh is asked for.
      expect(await wallet.load(), isA<Ok<WalletRevision, SyncFailure>>());
      expect(await wallet.load(), isA<Ok<WalletRevision, SyncFailure>>());

      final stale = wallet.balances.now;
      expect(stale.status, ValueStatus.stale);
      expect(stale.revision, stamp);
      expect(identical(stale.data, data), isTrue);
      expect(fixture.store.record(key)?.state.syncFailed, isTrue);
      final loads = fixture.source.loads(key);

      await _requestFrameRefresh(fixture.projections, key);

      expect(
        fixture.source.loads(key),
        loads,
        reason: 'a stamp already published as failed is not read again',
      );
      expect(wallet.balances.now.status, ValueStatus.stale);
      expect(identical(wallet.balances.now.data, data), isTrue);
      expect(fixture.source.maps(key), 1);
    },
  );

  test('a non-sync pending write retains the committed snapshot without '
      'reloading, and exact reads stay busy', () async {
    final key = fixture.key;
    final wallet = fixture.wallet;
    await fixture.fund();
    final before = wallet.balances.now;
    expect(wallet.balances.now.status, ValueStatus.ready);
    final loads = fixture.source.loads(key);

    fixture.store.begin(key, WriteIntent.receive, candidate: 4);
    await _requestFrameRefresh(fixture.projections, key);

    expect(
      fixture.source.loads(key),
      loads,
      reason: 'a writer holds the wallet: the refresh is not a read',
    );
    expect(wallet.balances.now.status, ValueStatus.stale);
    expect(wallet.balances.now.data, same(before.data));

    // Strictness is unchanged for protocol reads: an exact query still
    // refuses a wallet under another writer's intent.
    expect(
      await committedOwnership(wallet),
      isA<Err<OwnershipIndex, SyncFailure>>().having(
        (err) => err.failure,
        'failure',
        isA<SyncBusyFailure>(),
      ),
    );
    expect(fixture.source.maps(key), 1);
  });

  test(
    'a repair replacing a pending sync retains its snapshot as stale',
    () async {
      final key = fixture.key;
      final wallet = fixture.wallet;
      await fixture.fund();
      final before = wallet.balances.now;
      fixture.store.begin(key, WriteIntent.sync);
      expect(await wallet.load(), isA<Ok<WalletRevision, SyncFailure>>());
      expect(wallet.balances.now.status, ValueStatus.stale);

      fixture.store.requireRepair(key);
      await _requestFrameRefresh(fixture.projections, key);

      expect(wallet.balances.now.status, ValueStatus.stale);
      expect(wallet.balances.now.data, same(before.data));
    },
  );

  test(
    'a second sync cannot successfully load a snapshot older than its stamp',
    () async {
      final key = fixture.key;
      final wallet = fixture.wallet;
      await fixture.fund();
      final first = fixture.stampOf(key);
      final second = fixture.commitSync();
      fixture.store.begin(key, WriteIntent.sync);
      expect(second.revision, greaterThan(first.revision));

      expect(
        await wallet.load(),
        isA<Err<WalletRevision, SyncFailure>>().having(
          (error) => error.failure,
          'failure',
          isA<SyncBusyFailure>(),
        ),
      );
      expect(wallet.balances.now.status, ValueStatus.stale);
      expect(wallet.balances.now.revision, first);
    },
  );

  for (final lock in [false, true]) {
    test(
      'refresh cannot publish after ${lock ? 'lock' : 'grant replacement'}',
      () async {
        final directory = Directory.systemTemp.createTempSync(
          'refresh-catalogue-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final opened = await openFreshInventory(directory);
        final inventory = opened.inventory;
        addTearDown(() async {
          await inventory.close();
          await opened.admission.close();
        });
        final scoped = _Fixture.open(
          catalogue: SecretsWalletCatalog.foreground(inventory),
        );
        addTearDown(scoped.close);
        final key = scoped.key;
        await scoped.fund();
        await scoped.prepareStaleForExplicitRefresh();
        expect(scoped.wallet.balances.now.status, ValueStatus.stale);
        final wallet = scoped.wallet;
        final first = wallet.snapshot;
        expect(first, isNotNull);
        final seen = <WalletSnapshot?>[];
        addTearDown(wallet.snapshots.listen(seen.add).cancel);

        scoped.source.holdNext(key);
        final refreshing = _requestFrameRefresh(scoped.projections, key);
        try {
          await scoped.source
              .suspended(key)
              .timeout(const Duration(seconds: 5));
          if (lock) {
            expect(await inventory.lock(), isTrue);
          } else {
            final views = inventory.openedViews;
            if (views == null) throw StateError('Expected an opened view');
            expect(await views.activate(views.views.single.id), isA<Ok>());
          }
        } finally {
          scoped.source.release(key);
          await refreshing;
        }

        expect(scoped.projections.snapshotOf(key), isNull);
        expect(wallet.snapshot, isNull);
        expect(seen, [first, null]);
      },
    );
  }

  test('a refresh after a committed revision publishes the new snapshot at its own '
      'stamp', () async {
    final key = fixture.key;
    final wallet = fixture.wallet;
    await fixture.fund();
    final before = wallet.balances.now;
    final beforeSnapshot = wallet.snapshot;
    final beforeStamp = fixture.stampOf(key);
    expect(before.status, ValueStatus.ready);
    expect(before.data?.totalSat, BigInt.from(beforeStamp.revision));

    final committed = fixture.commitSync();
    expect(committed, isNot(beforeStamp));
    expect(committed.revision, beforeStamp.revision + 1);
    expect(wallet.snapshot, same(beforeSnapshot));

    await _requestFrameRefresh(fixture.projections, key);

    final after = wallet.balances.now;
    expect(after.status, ValueStatus.ready);
    expect(after.revision, committed);
    expect(after.data?.totalSat, BigInt.from(committed.revision));
    expect(identical(after.data, before.data), isFalse);
    expect(fixture.projections.snapshotOf(key)?.revision, committed);
    expect(fixture.source.maps(key), 2);
  });
}

/// The internal request issued after the runtime's final metadata reread. The
/// helper awaits only this wallet's coalesced drain; no public stream is added.
Future<void> _requestFrameRefresh(
  WalletProjections projections,
  WalletKey key,
) => projections.requestFrameRefresh(key);

/// One committed wallet (two for the parallel case) over a real revision store,
/// the real reader, and a source that answers like the native one.
///
/// The source maps a committed revision once, republishes that same data with
/// the durable stale flag at the same revision, and refuses while any write
/// intent holds the wallet. A snapshot is therefore only restorable by asking it.
final class _Fixture {
  final WalletKey key;
  final WalletKey sibling;
  final Directory directory;
  final RevisionStoreDatasource store;
  final _HookedRevisions revisions;
  final _RecordSource source;
  final WalletProjections projections;

  _Fixture._(
    this.key,
    this.sibling,
    this.directory,
    this.store,
    this.revisions,
    this.source,
    this.projections,
  );

  factory _Fixture.open({SecretsWalletCatalog? catalogue}) {
    final key = WalletKey(id: 'frame-refresh', network: BitcoinNetwork.testnet);
    final sibling = WalletKey(
      id: 'frame-refresh-sibling',
      network: BitcoinNetwork.testnet,
    );
    final directory = Directory.systemTemp.createTempSync('sync-refresh-');
    final store = RevisionStoreDatasource.openForeground(
      '${directory.path}/revisions.sqlite',
    );
    try {
      for (final walletKey in [key, sibling]) {
        store.begin(walletKey, WriteIntent.create);
        store.finish(walletKey);
      }
      final revisions = _HookedRevisions(SqliteWalletRevisionReader(store));
      final source = _RecordSource(store);
      final projections = WalletProjections(
        freezes: FreezeAuthority(MemoryFreezeStore()),
        revisions: revisions,
        changes: revisions.changes,
        source: source,
        catalogueSignal: catalogue?.walletCatalogue,
        bindCatalogue: catalogue?.bindWalletCatalogue,
        admitSyncFrame: (revision) {
          final record = store.record(revision.key);
          return record != null &&
              record.intent == WriteIntent.sync &&
              record.state.lifecycle == WalletLifecycle.pendingWrite &&
              record.state.stamp == revision;
        },
        blocksPublishedFrame: (revision) {
          final record = store.record(revision.key);
          return record != null &&
              record.intent != null &&
              (record.intent != WriteIntent.sync ||
                  record.state.stamp != revision);
        },
      );
      return _Fixture._(
        key,
        sibling,
        directory,
        store,
        revisions,
        source,
        projections,
      );
    } on Object {
      store.close();
      directory.deleteSync(recursive: true);
      rethrow;
    }
  }

  Wallet get wallet => walletOf(key);

  Wallet walletOf(WalletKey walletKey) =>
      walletOver(projections, walletKey, stampOf(walletKey).generation);

  WalletRevision stampOf(WalletKey walletKey) {
    final record = store.record(walletKey);
    if (record == null) {
      throw StateError('Missing revision for ${walletKey.id}');
    }
    return record.state.stamp;
  }

  /// Publishes the committed snapshot once, through an ordinary load.
  Future<void> fund([WalletKey? walletKey]) async {
    final loaded = await walletOf(walletKey ?? key).load();
    expect(loaded, isA<Ok<WalletRevision, SyncFailure>>());
  }

  /// Holds [walletKey] for a sync, then resolves it as a successful no-op
  /// between the load's initial witness and its settled read: the load keeps
  /// the snapshot it held and publishes it stale before any source reread.
  Future<void> resolveSyncDuringLoad([WalletKey? walletKey]) async {
    final target = walletKey ?? key;
    final previous = store.record(target);
    store.begin(target, WriteIntent.sync);
    revisions.beforeSecondRead(target, () {
      store.cancelUnchanged(target, previous, syncSucceeded: true);
    });
    final loaded = await walletOf(target).load();
    expect(loaded, isA<Ok<WalletRevision, SyncFailure>>());
  }

  /// Leaves a healthy stamp visually stale for the explicit refresh tests.
  Future<void> prepareStaleForExplicitRefresh([WalletKey? walletKey]) async {
    source.failure = const SyncBusyFailure();
    try {
      await resolveSyncDuringLoad(walletKey);
      // The fixture's reads settle in microtasks. Let any automatic pass see
      // the refusal before testing an explicit request.
      await Future<void>.delayed(Duration.zero);
    } finally {
      source.failure = null;
    }
  }

  /// Records a sync that failed at the current stamp without committing one.
  void failSync([WalletKey? walletKey]) {
    final target = walletKey ?? key;
    final previous = store.record(target);
    store.begin(target, WriteIntent.sync);
    store.cancelUnchanged(target, previous);
  }

  /// Commits the next revision through a sync intent.
  WalletRevision commitSync([WalletKey? walletKey]) {
    final target = walletKey ?? key;
    store.begin(target, WriteIntent.sync);
    return store.finish(target).stamp;
  }

  Future<void> close() async {
    try {
      await projections.close();
      await revisions.close();
    } finally {
      store.close();
      directory.deleteSync(recursive: true);
    }
  }
}

/// Reads the committed revision through the real reader, so every read
/// publishes what it finds exactly as the foreground does, and runs one hook
/// before a chosen read.
final class _HookedRevisions implements WalletRevisionReaderPort {
  final SqliteWalletRevisionReader _inner;
  final _beforeSecondRead = <WalletKey, void Function()>{};
  final _reads = <WalletKey, int>{};

  _HookedRevisions(this._inner);

  Stream<WalletRevisionState> get changes => _inner.changes;

  /// Runs [hook] before the second read of [key], then forgets it. A load reads
  /// twice: once before it maps, once before it publishes. A hook therefore
  /// lands after the initial witness and before the settled read, which is the
  /// only read that observes it.
  void beforeSecondRead(WalletKey key, void Function() hook) {
    _reads[key] = 0;
    _beforeSecondRead[key] = hook;
  }

  @override
  Future<Result<WalletRevisionState, SyncFailure>> read(WalletKey key) async {
    final reads = (_reads[key] ?? 0) + 1;
    _reads[key] = reads;
    if (reads == 2) _beforeSecondRead.remove(key)?.call();
    return _inner.read(key);
  }

  @override
  Stream<WalletRevisionState> watch(WalletKey key) => _inner.watch(key);

  Future<void> close() => _inner.close();
}

/// Answers like the native snapshot source over this store: one map per revision,
/// then that same data republished with the durable stale flag, and a refusal
/// while any write intent holds the wallet.
final class _RecordSource implements CatalogueSnapshotSource {
  final RevisionStoreDatasource _store;
  final _loads = <WalletKey, int>{};
  final _maps = <WalletKey, int>{};
  final _mapped = <WalletKey, WalletSnapshotData>{};
  final _holds = <WalletKey, _Hold>{};

  /// Fails every load with this failure while set.
  SyncFailure? failure;

  _RecordSource(this._store);

  int loads(WalletKey key) => _loads[key] ?? 0;

  int maps(WalletKey key) => _maps[key] ?? 0;

  /// Suspends the next load of [key] until [release].
  void holdNext(WalletKey key) => _holds[key] = _Hold();

  Future<void> suspended(WalletKey key) {
    final hold = _holds[key];
    if (hold == null) throw StateError('No suspended load for ${key.id}');
    return hold.entered.future;
  }

  void release(WalletKey key) {
    final hold = _holds.remove(key);
    if (hold == null) throw StateError('No suspended load for ${key.id}');
    hold.release.complete();
  }

  @override
  Future<Result<LoadedSnapshot, SyncFailure>> load(
    WalletKey key,
    MappedWalletSnapshot? current,
  ) => _answer(key);

  @override
  Future<Result<LoadedSnapshot, SyncFailure>> loadFrom(
    WalletKey key,
    MappedWalletSnapshot? current,
    WalletCatalogPort catalog,
  ) => _answer(key);

  Future<Result<LoadedSnapshot, SyncFailure>> _answer(WalletKey key) async {
    _loads[key] = loads(key) + 1;
    final hold = _holds[key];
    if (hold != null && !hold.taken) {
      hold.taken = true;
      hold.entered.complete();
      await hold.release.future;
    }
    if (failure case final failure?) return Err(failure);
    final record = _store.record(key);
    if (record == null) return const Err(SyncNotFoundFailure());
    // A write intent holds the wallet: the reader can serve only a cache it
    // does not admit, which this source models as busy.
    if (record.intent != null) return const Err(SyncBusyFailure());
    final state = record.state;
    final mapped = _mapped[key];
    final data = mapped == null || mapped.revision != state.stamp
        ? _map(state.stamp)
        : mapped;
    if (!identical(data, mapped)) {
      _mapped[key] = data;
      _maps[key] = maps(key) + 1;
    }
    return Ok((
      snapshot: MappedWalletSnapshot(data, stale: state.syncFailed),
      admitted: true,
    ));
  }

  @override
  Future<Result<DerivedAddress, SyncFailure>> derive(
    WalletKey key,
    Keychain keychain,
    int index,
  ) async => Ok(_address(keychain, index));

  static WalletSnapshotData _map(WalletRevision stamp) {
    final total = BigInt.from(stamp.revision);
    return WalletSnapshotData(
      revision: stamp,
      balances: Balances(
        confirmedSat: total,
        immatureSat: BigInt.zero,
        trustedPendingSat: BigInt.zero,
        untrustedPendingSat: BigInt.zero,
        spendableSat: total,
        totalSat: total,
      ),
      coins: CoinList(const []),
      transactions: ChainTransactionList([_transaction(stamp.revision)]),
      addresses: AddressBook(
        receiveIndex: 0,
        changeIndex: -1,
        receive: [_address(Keychain.external, 0)],
        change: const [],
      ),
      ownership: OwnershipIndex(
        revision: stamp,
        scripts: [
          Uint8List.fromList([stamp.revision]),
        ],
        outpoints: const [],
      ),
    );
  }

  static DerivedAddress _address(Keychain keychain, int index) =>
      DerivedAddress(
        keychain: keychain,
        index: index,
        address: 'addr-${keychain.name}-$index',
      );

  static BitcoinTransaction _transaction(int revision) => BitcoinTransaction(
    txid: 'tx-$revision',
    feeSat: 140,
    vsize: 140,
    confirmationTime: 1700000000,
    inputs: const [],
    outputs: [
      BitcoinOutput(
        vout: 0,
        valueSat: BigInt.from(revision),
        scriptPubkey: Uint8List(0),
        address: 'addr-external-0',
        isOwn: true,
        isChange: false,
      ),
    ],
    sentSat: 0,
    receivedSat: revision,
    isExplicitlyRbf: false,
  );
}

/// One suspended read: [entered] completes when a load reaches it, [release]
/// lets that load answer. Only the first load to arrive is held.
final class _Hold {
  final entered = Completer<void>();
  final release = Completer<void>();
  bool taken = false;
}
