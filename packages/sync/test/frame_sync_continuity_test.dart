import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart' show RuntimeAdmission;
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:secrets/storage.dart';
import 'package:sync/inventory.dart';
import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/freeze_authority.dart';
import 'package:sync/src/data/lease_diagnostics.dart';
import 'package:sync/src/data/native_store_paths.dart';
import 'package:sync/src/data/read/native_snapshot_source.dart';
import 'package:sync/src/data/read/wallet_snapshot_reader.dart';
import 'package:sync/src/data/sqlite_wallet_revision_reader.dart';
import 'package:sync/src/data/wallet_projections.dart';
import 'package:sync/src/data/write/datasources/native_store_errors.dart';
import 'package:sync/src/data/write/native_wallet_writer_repository.dart';
import 'package:sync/src/data/write/native_write_session.dart';
import 'package:sync/src/data/write/writer_lock.dart';
import 'package:sync/src/data/write/writer_session.dart';
import 'package:sync/src/data/write/writer_sync_operation.dart';
import 'package:sync/src/public/sync.dart' show walletOver;
import 'package:sync/sync.dart';
import 'package:sync/testing.dart';
import 'package:sync/write.dart';

import '../../secrets/test/support/open_inventory.dart';
import 'support/connections.dart';
import 'support/native_funding.dart' show fundBitcoinNativeStore;
import 'support/projection_fakes.dart' show ScriptedRevisions;
import 'support/regtest_wallet.dart' show regtestDescriptor;

/// A sync a real [WriterSession] runs: it completes [entered] only once the
/// durable sync intent is recorded and the real writer lease is held, then
/// stays suspended until [release]. It reports no native change, so a clean
/// release commits no revision.
final class _HeldSync implements WriterSyncOperation, WriterSyncChanges {
  final entered = Completer<void>();
  final release = Completer<void>();

  @override
  bool get hasChanges => false;

  @override
  Future<Result<void, SyncFailure>> execute(
    PublicWalletDescriptor descriptor, {
    required int? issuedReceiveIndex,
  }) async {
    if (!entered.isCompleted) entered.complete();
    await release.future;
    return const Ok(null);
  }
}

LeaseDiagnostics _lease() => LeaseDiagnostics(
  role: LeaseRole.writer,
  intent: LeaseIntent.sync,
  sink: (_, _) {},
);

final class _DelayedUnfreeze implements FreezeStorePort {
  final _store = MemoryFreezeStore();
  final entered = Completer<void>();
  final release = Completer<void>();

  @override
  Future<Result<List<FrozenOutpoint>, SyncFailure>> readAll() =>
      _store.readAll();

  @override
  Future<Result<void, SyncFailure>> freeze(List<FrozenOutpoint> rows) =>
      _store.freeze(rows);

  @override
  Future<Result<void, SyncFailure>> unfreeze(List<Outpoint> outpoints) async {
    entered.complete();
    await release.future;
    return _store.unfreeze(outpoints);
  }
}

final class _HeldReceive implements ReservedAddressPort {
  final entered = Completer<void>();
  final release = Completer<void>();
  bool armed = false;

  @override
  Future<Result<bool, SyncFailure>> isReserved(
    WalletKey key,
    String address,
  ) async {
    if (armed) {
      armed = false;
      entered.complete();
      await release.future;
    }
    return const Ok(false);
  }
}

final class _GatedRevisionReader implements WalletRevisionReaderPort {
  final WalletRevisionReaderPort _delegate;
  Future<void> Function()? beforeRead;
  SyncFailure? nextFailure;
  int reads = 0;

  _GatedRevisionReader(this._delegate);

  @override
  Future<Result<WalletRevisionState, SyncFailure>> read(WalletKey key) async {
    reads++;
    final gate = beforeRead;
    beforeRead = null;
    if (gate != null) await gate();
    final failure = nextFailure;
    nextFailure = null;
    if (failure != null) return Err(failure);
    return _delegate.read(key);
  }

  @override
  Stream<WalletRevisionState> watch(WalletKey key) => _delegate.watch(key);
}

final class _CountedAdmission implements ReadAdmissionPort {
  final ReadAdmissionPort delegate;
  int attempts = 0;
  int refusals = 0;
  final admittedStamps = <WalletRevision>[];
  Future<void> Function()? beforeBusyResult;
  void Function()? afterAcquire;

  _CountedAdmission(this.delegate);

  @override
  Future<Result<ReadLease, SyncFailure>> acquire(WalletKey key) async {
    attempts++;
    final result = await delegate.acquire(key);
    if (result case Ok(:final value)) {
      admittedStamps.add(value.revision);
      final acquired = afterAcquire;
      afterAcquire = null;
      acquired?.call();
    }
    if (result case Err(failure: SyncBusyFailure())) {
      refusals++;
      final barrier = beforeBusyResult;
      beforeBusyResult = null;
      await barrier?.call();
    }
    return result;
  }
}

final class _CountedCatalog implements WalletCatalogPort {
  final WalletCatalogPort _delegate;
  final _CountedCatalog? _counter;
  int hydrationRequests = 0;
  Future<void> Function()? beforeFind;

  _CountedCatalog(this._delegate, [this._counter]);

  @override
  Future<Result<PublicWalletDescriptor, SyncFailure>> find(
    WalletKey key,
  ) async {
    final counter = _counter ?? this;
    counter.hydrationRequests++;
    final gate = counter.beforeFind;
    counter.beforeFind = null;
    if (gate != null) await gate();
    return _delegate.find(key);
  }

  @override
  Future<Result<List<PublicWalletDescriptor>, SyncFailure>> list() =>
      _delegate.list();
}

/// Isolates revision and writer notifications from the independent lease wake.
final class _NotifyOnlySource implements FencedSnapshotSource {
  final NativeSnapshotSource _native;

  _NotifyOnlySource(this._native);

  @override
  void Function()? watchLeaseRelease(WalletKey key, void Function() wake) =>
      null;

  @override
  Future<Result<FencedSnapshot, SyncFailure>> loadFenced(
    WalletKey key,
    MappedWalletSnapshot? current,
    WalletCatalogPort? catalogue, {
    void Function()? beforeAdmission,
  }) => _native.loadFenced(
    key,
    current,
    catalogue,
    beforeAdmission: beforeAdmission,
  );

  @override
  Future<Result<LoadedSnapshot, SyncFailure>> load(
    WalletKey key,
    MappedWalletSnapshot? current,
  ) => _native.load(key, current);

  @override
  Future<Result<DerivedAddress, SyncFailure>> derive(
    WalletKey key,
    Keychain keychain,
    int index,
  ) => _native.derive(key, keychain, index);
}

final class _ReadbackLabels implements FreezeStorePort {
  final rows = MemoryFreezeStore();
  bool failReadback = false;

  @override
  Future<Result<List<FrozenOutpoint>, SyncFailure>> readAll() async =>
      failReadback ? const Err(SyncStorageFailure()) : rows.readAll();

  @override
  Future<Result<void, SyncFailure>> freeze(List<FrozenOutpoint> outpoints) =>
      rows.freeze(outpoints);

  @override
  Future<Result<void, SyncFailure>> unfreeze(List<Outpoint> outpoints) =>
      rows.unfreeze(outpoints);
}

// The refusal, local release, revision read and readiness of a same-stamp
// fence settle in microtasks. Cross one event boundary, not a time budget.
Future<void> _flushPublication() => Future<void>(() {});

final _busyLoad = isA<Err<WalletRevision, SyncFailure>>().having(
  (result) => result.failure,
  'failure',
  isA<SyncBusyFailure>(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BullSdk.init);

  late Directory temp;
  late String directory;
  late ({SecretsInventory inventory, RuntimeAdmission admission}) opened;
  late FixtureConnections connections;
  late WalletNativeRuntime runtime;
  late SecretsWalletCatalog catalog;
  late BitcoinWalletDescriptor bitcoin;
  late WalletKey liquid;
  late Map<String, dynamic> liquidFixture;
  late ForegroundStores stores;
  late _DelayedUnfreeze labels;
  late _HeldReceive heldReceive;
  _HeldSync? held;
  RevisionStoreDatasource? writerStore;
  SqliteWalletRevisionReader? writerReader;
  Future<Result<WriterOutcome, SyncFailure>>? pendingSync;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('frame-sync-continuity-');
    directory = '${temp.path}/native';
    final fixture = await openFreshInventory(temp);
    opened = (inventory: fixture.inventory, admission: fixture.admission);
    connections = FixtureConnections([]);
    catalog = SecretsWalletCatalog.foreground(opened.inventory);
    labels = _DelayedUnfreeze();
    runtime = WalletNativeRuntime.open(
      catalog: catalog,
      reserved: heldReceive = _HeldReceive(),
      inputReservations: NoInputReservations(),
      deleteCatalogEntry: SecretsWalletCatalog.removal(opened.inventory),
      sync: ElectrumSync(
        connections: connections,
        documentsDirectory: () async => throw StateError('Unexpected sync'),
        readRevision: (_) async => throw StateError('Unexpected sync'),
      ),
      documentsDirectory: () async => directory,
      freezes: labels,
      connections: connections,
      onStoresOpened: (opened) => stores = opened,
    );
    final vector = regtestDescriptor();
    bitcoin = BitcoinWalletDescriptor(
      key: WalletKey(
        id: '${vector.origin}:regtest',
        network: BitcoinNetwork.regtest,
      ),
      scriptType: vector.scriptType,
      origin: vector.origin,
      externalDescriptor: vector.externalDescriptor,
      internalDescriptor: vector.internalDescriptor,
    );
    liquid = WalletKey(
      id: 'elwpkh([73c5da0a/84h/1h/0h]):regtest',
      network: LiquidNetwork.regtest,
    );
    liquidFixture = jsonDecode(
      await File('test/fixtures/retained_liquid_deposit.json').readAsString(),
    ) as Map<String, dynamic>;
    valueOf(
      await opened.inventory.registerWallet(
        watchOnlyWallet(
          bitcoin.key.id,
          network: 'bitcoinRegtest',
          external: bitcoin.externalDescriptor,
          internal: bitcoin.internalDescriptor,
        ),
      ),
    );
    valueOf(
      await opened.inventory.registerWallet(
        watchOnlyWallet(
          liquid.id,
          network: 'liquidRegtest',
          external: liquidFixture['descriptor'] as String,
        ),
      ),
    );
  });

  tearDown(() async {
    if (held case final suspended?) {
      if (!suspended.release.isCompleted) suspended.release.complete();
    }
    if (pendingSync case final pending?) await pending;
    if (!heldReceive.release.isCompleted) heldReceive.release.complete();
    await writerReader?.close();
    writerStore?.close();
    valueOf(await runtime.close());
    await opened.inventory.close();
    await opened.admission.close();
    await temp.delete(recursive: true);
    // No pass ever reached the fixture's connection port: no network.
    expect(connections.attempts, 0);
  });

  /// Funds [key]'s real native store and commits the revision it wrote.
  Future<WalletRevision> fund(
    WalletKey key,
    Future<void> Function() fundNative,
  ) async {
    valueOf(await runtime.initialize());
    // A known receive address is part of the funded wallet's address book.
    expect(valueOf(await runtime.receive(key)).address, isNotEmpty);
    final store = RevisionStoreDatasource.openExisting(
      revisionStorePath(directory),
    );
    writerStore = store;
    writerReader = SqliteWalletRevisionReader(store);
    store.begin(key, WriteIntent.sync);
    await fundNative();
    final stamp = store.finish(key).stamp;
    valueOf(await runtime.refreshAllLocalStates());
    return stamp;
  }

  Future<
    ({
      Wallet wallet,
      WalletProjections projections,
      ScriptedRevisions revisions,
      _CountedAdmission admission,
      _CountedCatalog catalog,
      _ReadbackLabels labels,
      FreezeAuthority freezes,
    })
  >
  policyFixture({
    bool bound = false,
    bool cold = false,
    bool notifyOnly = false,
  }) async {
    final key = bitcoin.key;
    final stamp = await fund(
      key,
      () async => fundBitcoinNativeStore(directory, bitcoin),
    );
    final revisions = ScriptedRevisions(key)
      ..state = valueOf(await stores.revisions.read(key));
    final admission = _CountedAdmission(stores.reader.liquidAdmission);
    final counted = _CountedCatalog(catalog);
    final reader = WalletSnapshotReader(
      documentsDirectory: directory,
      readiness: stores.reader.readiness,
      requiredSchemaVersion: stores.reader.requiredSchemaVersion,
      revisions: stores.revisions,
      liquidAdmission: admission,
    );
    final labels = _ReadbackLabels();
    final freezes = FreezeAuthority(labels);
    addTearDown(freezes.close);
    valueOf(await freezes.read());
    final source = NativeSnapshotSource(reader, counted);
    final projections = WalletProjections(
      revisions: revisions,
      changes: revisions.changes.stream,
      source: notifyOnly ? _NotifyOnlySource(source) : source,
      freezes: freezes,
      catalogueSignal: bound ? catalog.walletCatalogue : null,
      bindCatalogue: bound
          ? (stamp) {
              final binding = catalog.bindWalletCatalogue(stamp);
              return binding == null ? null : _CountedCatalog(binding, counted);
            }
          : null,
    );
    addTearDown(revisions.changes.close);
    addTearDown(projections.close);
    final wallet = walletOver(projections, key, stamp.generation);
    if (!cold) {
      expect(valueOf(await wallet.load()), stamp);
      expect(wallet.snapshot?.coins?.spendable.single.frozen, isFalse);
    }
    return (
      wallet: wallet,
      projections: projections,
      revisions: revisions,
      admission: admission,
      catalog: counted,
      labels: labels,
      freezes: freezes,
    );
  }

  Future<Result<WalletRevision, SyncFailure>> Function() loadOnPolicy(
    Wallet wallet,
    FreezeAuthority freezes,
  ) {
    Future<Result<WalletRevision, SyncFailure>>? load;
    // FreezeAuthority delivers synchronously. Enqueue before the publication
    // drain's microtask, not after awaiting the Labels operation.
    addTearDown(freezes.changes.listen((_) => load ??= wallet.load()).cancel);
    return () => load ?? fail('Labels did not enqueue a load');
  }

  for (final (explicit, hold) in [
    for (final explicit in [false, true])
      for (final hold in [
        'reader',
        'spend',
        'refusal in flight',
        'readback',
        if (explicit) 'final fence in flight',
      ])
        (explicit, hold),
  ]) {
    final kind = explicit
        ? 'coalesced explicit load'
        : 'policy-only native fence';
    test('$kind wakes after $hold releases', () async {
      final fixture = await policyFixture();
      final (
        :wallet,
        :projections,
        :admission,
        :freezes,
        :labels,
        catalog: counted,
        :revisions,
      ) = fixture;
      final key = wallet.key;
      final previous = wallet.snapshot;
      final outpoint = previous?.coins?.spendable.single.outpoint;
      if (outpoint == null) fail('Expected funded native coin');
      final row = FrozenOutpoint(outpoint, origin: key.id);
      final seen = <WalletSnapshot?>[];
      addTearDown(wallet.snapshots.listen(seen.add).cancel);

      if (hold == 'readback') {
        labels.failReadback = true;
        valueOf(await freezes.freeze([row]));
        await projections.settlePublication(key);
        expect(wallet.snapshot?.coins, isNull);
        expect(labels.rows.rows, {row});
      }

      final explicitLoad = explicit ? loadOnPolicy(wallet, freezes) : null;
      final atFinalFence = hold == 'final fence in flight';
      final releaseBeforeBusy = hold == 'refusal in flight' || atFinalFence;
      late final Future<void> Function() release;
      if (hold == 'spend') {
        final entered = Completer<void>();
        final leave = Completer<void>();
        final spend = runtime.withBitcoinRevisionAdmission(key, (stamp) async {
          entered.complete();
          expect(stamp, revisions.state.stamp);
          await leave.future;
        });
        // Refusal must fail the test rather than hang on the entry barrier.
        await Future.any([
          entered.future,
          spend.then((_) => fail('Spend admission did not stay open')),
        ]);
        release = () async {
          if (!leave.isCompleted) leave.complete();
          valueOf(await spend);
        };
      } else if (atFinalFence) {
        WriterLock? holder;
        // Let the real hydration lease succeed, then take the same physical
        // lock on its release, before the mapped candidate reaches the fence.
        admission.afterAcquire = () {
          expect(
            WriterLock.watchLocalRelease(directory, key, () {
              holder = valueOf(WriterLock.acquire(directory, key));
            }),
            isNotNull,
          );
        };
        release = () async => holder?.release();
      } else {
        release = valueOf(await stores.reader.liquidAdmission.acquire(key))
            .release;
      }
      addTearDown(release);

      final before = wallet.snapshot;
      final attempts = admission.attempts;
      final refused = Completer<void>();
      final returnBusy = Completer<void>();
      admission.beforeBusyResult = () async {
        refused.complete();
        if (releaseBeforeBusy) await returnBusy.future;
      };
      addTearDown(() {
        if (!returnBusy.isCompleted) returnBusy.complete();
      });
      labels.failReadback = false;
      if (hold == 'readback') {
        valueOf(await freezes.read());
      } else {
        valueOf(await freezes.freeze([row]));
      }
      await refused.future;
      expect(wallet.snapshot, same(before));
      expect(seen.last, same(before));
      expect(admission.refusals, 1);
      final requestsBeforeRelease = explicit ? 2 : 1;
      expect(counted.hydrationRequests, requestsBeforeRelease);

      if (releaseBeforeBusy) {
        // The exact SQLite refusal already happened. Release before the
        // fence can return Busy to the drain, not after it parks.
        await release();
        await _flushPublication();
        expect(wallet.snapshot, same(before));
        returnBusy.complete();
      }
      if (explicitLoad != null) {
        expect(await explicitLoad(), _busyLoad);
      }
      if (!releaseBeforeBusy) {
        await projections.settlePublication(key);
        await _flushPublication();
        expect(admission.attempts, attempts + 1);
        expect(wallet.snapshot, same(before));
        if (hold == 'reader') {
          // A different wallet's physical release must not wake this slot.
          valueOf(WriterLock.acquire(directory, liquid)).release();
          await _flushPublication();
          expect(admission.attempts, attempts + 1);
        }
        await release();
      }
      await _flushPublication();
      await projections.settlePublication(key);
      expect(
        valueOf(await stores.revisions.read(key)).stamp,
        revisions.state.stamp,
      );
      expect(counted.hydrationRequests, requestsBeforeRelease);
      expect(wallet.snapshot?.utxos, same(previous?.utxos));
      expect(seen.last?.coins?.frozen.single.outpoint, outpoint);
      expect(
        seen.map((value) => value?.coins?.frozen.length),
        hold == 'readback' ? [0, null, 1] : [0, 1],
      );
      expect(admission.attempts, attempts + (atFinalFence ? 3 : 2));
    });
  }

  for (final (explicit, end) in [
    for (final explicit in [false, true])
      for (final end in ['delete', 'generation', 'revoke', 'close'])
        (explicit, end),
  ]) {
    final kind = explicit
        ? 'coalesced explicit load'
        : 'policy-only native fence';
    test('$kind discards the parked wait on $end', () async {
      final fixture = await policyFixture(bound: end == 'revoke');
      final (
        :wallet,
        :projections,
        :admission,
        :freezes,
        :revisions,
        catalog: _,
        labels: _,
      ) = fixture;
      final key = wallet.key;
      final outpoint = wallet.snapshot?.coins?.spendable.single.outpoint;
      if (outpoint == null) fail('Expected funded native coin');
      final seen = <WalletSnapshot?>[];
      addTearDown(wallet.snapshots.listen(seen.add).cancel);
      final lease = valueOf(await stores.reader.liquidAdmission.acquire(key));
      addTearDown(lease.release);
      final explicitLoad = explicit ? loadOnPolicy(wallet, freezes) : null;
      valueOf(await freezes.freeze([FrozenOutpoint(outpoint, origin: key.id)]));
      await projections.settlePublication(key);
      if (explicitLoad != null) {
        expect(await explicitLoad(), _busyLoad);
      }
      expect(admission.refusals, 1);
      switch (end) {
        case 'delete':
          revisions.delete();
          revisions.emit();
        case 'generation':
          revisions.reimport();
          revisions.emit();
        case 'revoke':
          expect(await opened.inventory.lock(), isTrue);
        case 'close':
          await projections.close();
      }
      await _flushPublication();
      await projections.settlePublication(key);
      expect(seen.last, isNull);
      final events = seen.length;
      final attempts = admission.attempts;
      var reads = 0;
      revisions.beforeRead = () => reads++;
      await lease.release();
      await _flushPublication();
      expect(reads, 0);
      expect(admission.attempts, attempts);
      expect(seen, hasLength(events));
    });
  }

  test('policy changes coalesce behind one native lease wake', () async {
    final fixture = await policyFixture();
    final wallet = fixture.wallet;
    final key = wallet.key;
    final before = wallet.snapshot;
    final outpoint = before?.coins?.spendable.single.outpoint;
    if (outpoint == null) fail('Expected funded native coin');
    final row = FrozenOutpoint(outpoint, origin: key.id);
    final lease = valueOf(await stores.reader.liquidAdmission.acquire(key));
    addTearDown(lease.release);
    final seen = <WalletSnapshot?>[];
    addTearDown(wallet.snapshots.listen(seen.add).cancel);
    final attempts = fixture.admission.attempts;

    valueOf(await fixture.freezes.freeze([row]));
    await fixture.projections.settlePublication(key);
    valueOf(await fixture.freezes.unfreeze([outpoint]));
    await fixture.projections.settlePublication(key);
    valueOf(await fixture.freezes.freeze([row]));
    await fixture.projections.settlePublication(key);
    expect(fixture.admission.attempts, attempts + 1);
    expect(seen, [before]);

    await lease.release();
    await lease.release();
    await _flushPublication();
    expect(seen.map((value) => value?.coins?.frozen.length), [0, 1]);
    expect(fixture.admission.attempts, attempts + 2);
    expect(fixture.catalog.hydrationRequests, 1);
  });

  test('parked policy lets later explicit loads run and publishes the latest Labels', () async {
    final fixture = await policyFixture();
    final wallet = fixture.wallet;
    final key = wallet.key;
    final before = wallet.snapshot;
    final outpoint = before?.coins?.spendable.single.outpoint;
    if (outpoint == null) fail('Expected funded native coin');
    final row = FrozenOutpoint(outpoint, origin: key.id);
    final lease = valueOf(await stores.reader.liquidAdmission.acquire(key));
    addTearDown(lease.release);
    final seen = <WalletSnapshot?>[];
    addTearDown(wallet.snapshots.listen(seen.add).cancel);
    final attempts = fixture.admission.attempts;

    final explicitLoad = loadOnPolicy(wallet, fixture.freezes);
    valueOf(await fixture.freezes.freeze([row]));
    expect(await explicitLoad(), _busyLoad);
    await fixture.projections.settlePublication(key);
    valueOf(await fixture.freezes.unfreeze([outpoint]));
    await fixture.projections.settlePublication(key);
    expect(await wallet.load(), _busyLoad);
    expect(seen, [before]);
    expect(fixture.admission.attempts, attempts + 2);

    await lease.release();
    await _flushPublication();
    expect(seen.map((value) => value?.coins?.frozen.length), [0, 0]);
    expect(seen.last?.coins?.spendable.single.outpoint, outpoint);
    expect(fixture.admission.attempts, attempts + 3);
    expect(fixture.catalog.hydrationRequests, 3);
  });

  test('parked policy does not reuse facts after a newer commit', () async {
    final fixture = await policyFixture();
    final wallet = fixture.wallet;
    final key = wallet.key;
    final before = wallet.snapshot;
    final outpoint = before?.coins?.spendable.single.outpoint;
    final store = writerStore;
    if (outpoint == null || store == null) fail('Expected funded native store');
    final lease = valueOf(await stores.reader.liquidAdmission.acquire(key));
    addTearDown(lease.release);
    final explicitLoad = loadOnPolicy(wallet, fixture.freezes);
    valueOf(
      await fixture.freezes.freeze([FrozenOutpoint(outpoint, origin: key.id)]),
    );
    expect(await explicitLoad(), _busyLoad);
    await fixture.projections.settlePublication(key);

    final released = lease.release();
    final writer = valueOf(WriterLock.acquire(directory, key));
    try {
      // Commit before the queued release notification reaches the drain.
      store.begin(key, WriteIntent.sync);
      fixture.revisions.state = store.finish(key);
    } finally {
      writer.release();
    }
    final loaded = wallet.load();
    await released;
    expect(valueOf(await loaded), fixture.revisions.state.stamp);
    expect(wallet.snapshot?.utxos, isNot(same(before?.utxos)));
    expect(wallet.snapshot?.coins?.frozen.single.outpoint, outpoint);
    expect(fixture.catalog.hydrationRequests, 3);
  });

  for (final mode in [
    'spend with Labels',
    'reader without Labels',
    'final fence',
  ]) {
    test(
      'newer native revision wakes after $mode refuses publication',
      () async {
        final fixture = await policyFixture();
        final wallet = fixture.wallet;
        final key = wallet.key;
        final before = wallet.snapshot;
        final outpoint = before?.coins?.spendable.single.outpoint;
        if (before == null || outpoint == null) {
          fail('Expected funded native snapshot');
        }
        final prior = fixture.revisions.state.stamp;
        final issued = valueOf(await runtime.receive(key, advance: true));
        fixture.revisions.state = valueOf(await stores.revisions.read(key));
        final committed = fixture.revisions.state.stamp;
        expect(committed.generation, prior.generation);
        expect(committed.revision, greaterThan(prior.revision));
        expect(issued.index, greaterThan(before.addresses.receiveIndex));

        final seen = <WalletSnapshot?>[];
        addTearDown(wallet.snapshots.listen(seen.add).cancel);
        final catalogueEntered = Completer<void>();
        final resumeCatalogue = Completer<void>();
        addTearDown(() {
          if (!resumeCatalogue.isCompleted) resumeCatalogue.complete();
        });
        fixture.catalog.beforeFind = () async {
          catalogueEntered.complete();
          await resumeCatalogue.future;
        };

        final labelsChanged = mode != 'reader without Labels';
        final atFinalFence = mode == 'final fence';
        final explicit = atFinalFence
            ? loadOnPolicy(wallet, fixture.freezes)
            : null;
        if (labelsChanged) {
          valueOf(
            await fixture.freezes.freeze([
              FrozenOutpoint(outpoint, origin: key.id),
            ]),
          );
        } else {
          fixture.revisions.emit();
        }
        await catalogueEntered.future;

        late final Future<void> Function() release;
        if (mode == 'spend with Labels') {
          final entered = Completer<WalletRevision>();
          final leave = Completer<void>();
          final spend = runtime.withBitcoinRevisionAdmission(key, (
            stamp,
          ) async {
            entered.complete(stamp);
            await leave.future;
          });
          release = () async {
            if (!leave.isCompleted) leave.complete();
            valueOf(await spend);
          };
          addTearDown(release);
          expect(
            await Future.any([
              entered.future,
              spend.then((_) => fail('Spend admission did not stay open')),
            ]),
            committed,
          );
        } else if (atFinalFence) {
          WriterLock? holder;
          fixture.admission.afterAcquire = () {
            expect(
              WriterLock.watchLocalRelease(directory, key, () {
                holder = valueOf(WriterLock.acquire(directory, key));
              }),
              isNotNull,
            );
          };
          release = () async => holder?.release();
          addTearDown(release);
        } else {
          release = valueOf(await stores.reader.liquidAdmission.acquire(key))
              .release;
          addTearDown(release);
        }
        final refused = Completer<void>();
        final returnBusy = Completer<void>();
        addTearDown(() {
          if (!returnBusy.isCompleted) returnBusy.complete();
        });
        fixture.admission.beforeBusyResult = () async {
          refused.complete();
          if (atFinalFence) await returnBusy.future;
        };
        resumeCatalogue.complete();
        await refused.future;
        expect(fixture.admission.refusals, 1);
        expect(fixture.catalog.hydrationRequests, 2);
        expect(seen, [before]);
        expect(wallet.balances.now.revision, prior);

        if (atFinalFence) {
          await release();
          await _flushPublication();
          expect(seen, [before]);
          returnBusy.complete();
          expect(await explicit?.call(), _busyLoad);
        } else {
          await fixture.projections.settlePublication(key);
          expect(fixture.catalog.hydrationRequests, 2);
          await release();
        }
        // The retry must enter the catalogue in microtasks after release, even
        // if the subsequent R1 native open needs to await filesystem work.
        await _flushPublication();
        expect(fixture.catalog.hydrationRequests, 3);
        await fixture.projections.settlePublication(key);
        // A native open can finish on a later turn than the first barrier.
        // Flush that publication's stream delivery after the drain settles.
        await _flushPublication();
        expect(wallet.balances.now.revision, committed);
        expect(wallet.snapshot?.addresses.receiveIndex, issued.index);
        expect(wallet.snapshot?.addresses.receive.last.address, issued.address);
        expect(seen, [before, wallet.snapshot]);
        final coins = wallet.snapshot?.coins;
        expect(
          (labelsChanged ? coins?.frozen : coins?.spendable)?.single.outpoint,
          outpoint,
        );
        expect(fixture.admission.admittedStamps, [
          prior,
          prior,
          if (atFinalFence) committed,
          committed,
          committed,
        ]);
      },
    );
  }

  for (final admission in ['hydration', 'final fence']) {
    test(
      'explicit busy $admission without outstanding publication does not retry',
      () async {
        final fixture = await policyFixture();
        final wallet = fixture.wallet;
        final key = wallet.key;
        final prior = wallet.snapshot;
        late final Future<void> Function() release;
        if (admission == 'final fence') {
          WriterLock? holder;
          fixture.admission.afterAcquire = () {
            expect(
              WriterLock.watchLocalRelease(directory, key, () {
                holder = valueOf(WriterLock.acquire(directory, key));
              }),
              isNotNull,
            );
          };
          release = () async => holder?.release();
        } else {
          release = valueOf(await stores.reader.liquidAdmission.acquire(key))
              .release;
        }
        addTearDown(release);
        final seen = <WalletSnapshot?>[];
        addTearDown(wallet.snapshots.listen(seen.add).cancel);
        expect(await wallet.load(), _busyLoad);
        await fixture.projections.settlePublication(key);
        final attempts = fixture.admission.attempts;
        expect(fixture.admission.refusals, 1);
        var reads = 0;
        fixture.revisions.beforeRead = () => reads++;
        await release();
        await _flushPublication();
        expect(reads, 0);
        expect(fixture.admission.attempts, attempts);
        expect(fixture.catalog.hydrationRequests, 2);
        expect(seen, [prior]);
      },
    );
  }

  test(
    'a same-stamp sync failure wakes a blocked native status update',
    () async {
      final fixture = await policyFixture();
      final wallet = fixture.wallet;
      final key = wallet.key;
      final before = wallet.balances.now;
      final store = writerStore;
      if (store == null) fail('Expected a native revision store');
      final writer = valueOf(WriterLock.acquire(directory, key));
      try {
        final prior = store.record(key);
        store.begin(key, WriteIntent.sync);
        final failed = store.cancelUnchanged(key, prior);
        if (failed == null) fail('Expected a failed sync revision');
        expect(failed.stamp, before.revision);
        expect(failed.syncFailed, isTrue);
        fixture.revisions.state = failed;
      } finally {
        writer.release();
      }
      final lease = valueOf(await stores.reader.liquidAdmission.acquire(key));
      addTearDown(lease.release);
      fixture.revisions.emit();
      await _flushPublication();
      await fixture.projections.settlePublication(key);
      expect(fixture.admission.refusals, 1);
      expect(wallet.balances.now.status, ValueStatus.ready);
      await lease.release();
      await _flushPublication();
      await fixture.projections.settlePublication(key);
      expect(wallet.balances.now.status, ValueStatus.stale);
      expect(wallet.balances.now.revision, before.revision);
      expect(wallet.balances.now.data, same(before.data));
      expect(fixture.catalog.hydrationRequests, 3);
    },
  );

  for (final (explicit, atFence, observed) in [
    (true, false, true),
    (true, true, true),
    (false, false, true),
    (false, true, true),
    (true, false, false),
  ]) {
    final demand = !observed
        ? 'bound restore without observers'
        : explicit
        ? 'explicit restore'
        : 'requested refresh';
    final phase = atFence ? 'final fence' : 'hydration';
    test('cold $demand wakes when $phase releases', () async {
      final fixture = await policyFixture(cold: true, bound: !observed);
      final wallet = fixture.wallet;
      final key = wallet.key;
      final stamp = fixture.revisions.state.stamp;
      final seen = <WalletSnapshot?>[];
      final replay = <WalletSnapshot?>[if (observed) null];
      var revisionReads = 0;
      fixture.revisions.beforeRead = () => revisionReads++;
      if (observed) addTearDown(wallet.snapshots.listen(seen.add).cancel);
      await _flushPublication();
      expect(seen, replay);
      expect(wallet.snapshot, isNull);
      expect(revisionReads, 0);
      expect(fixture.catalog.hydrationRequests, 0);

      late final Future<void> Function() release;
      if (atFence) {
        WriterLock? holder;
        fixture.admission.afterAcquire = () {
          expect(
            WriterLock.watchLocalRelease(directory, key, () {
              holder = valueOf(WriterLock.acquire(directory, key));
            }),
            isNotNull,
          );
        };
        release = () async => holder?.release();
        addTearDown(release);
      } else {
        final entered = Completer<WalletRevision>();
        final leave = Completer<void>();
        final spend = runtime.withBitcoinRevisionAdmission(key, (stamp) async {
          entered.complete(stamp);
          await leave.future;
        });
        release = () async {
          if (!leave.isCompleted) leave.complete();
          valueOf(await spend);
        };
        addTearDown(release);
        expect(
          await Future.any([
            entered.future,
            spend.then((_) => fail('Spend admission did not stay open')),
          ]),
          stamp,
        );
      }
      final refused = Completer<void>();
      final returnBusy = Completer<void>();
      addTearDown(() {
        if (!returnBusy.isCompleted) returnBusy.complete();
      });
      fixture.admission.beforeBusyResult = () async {
        refused.complete();
        if (atFence) await returnBusy.future;
      };
      final attempt = explicit
          ? wallet.load().then((result) => expect(result, _busyLoad))
          : fixture.projections.requestFrameRefresh(key);
      await refused.future;
      expect(fixture.admission.refusals, 1);
      expect(seen, replay);
      if (atFence) {
        await release();
        await _flushPublication();
        expect(seen, replay);
        returnBusy.complete();
      }
      await attempt;
      await fixture.projections.settlePublication(key);
      if (!atFence) {
        expect(seen, replay);
        expect(fixture.catalog.hydrationRequests, 1);
        await release();
      }
      // The wake reaches the catalogue in microtasks, before any native file I/O.
      await _flushPublication();
      expect(fixture.catalog.hydrationRequests, 2);
      await fixture.projections.settlePublication(key);
      await _flushPublication();
      final snapshot = wallet.snapshot;
      expect(snapshot?.balances.totalSat, BigInt.from(54321));
      expect(snapshot?.coins?.spendable.single.frozen, isFalse);
      expect(snapshot?.addresses.receive, isNotEmpty);
      expect(seen, [
        if (observed) ...[null, snapshot],
      ]);
      expect(wallet.balances.now.revision, stamp);
      expect(valueOf(await stores.revisions.read(key)).stamp, stamp);
      expect(fixture.admission.admittedStamps, [
        if (atFence) stamp,
        stamp,
        stamp,
      ]);
    });
  }

  for (final end in [
    'not found',
    'delete',
    'generation',
    'revoke',
    'queued revoke and reopen',
    'close',
  ]) {
    test('cold publication wake is cancelled by $end', () async {
      final fixture = await policyFixture(
        cold: true,
        bound: end == 'revoke' || end == 'queued revoke and reopen',
      );
      final wallet = fixture.wallet;
      final key = wallet.key;
      final seen = <WalletSnapshot?>[];
      addTearDown(wallet.snapshots.listen(seen.add).cancel);
      final lease = valueOf(await stores.reader.liquidAdmission.acquire(key));
      addTearDown(lease.release);
      expect(await wallet.load(), _busyLoad);
      await fixture.projections.settlePublication(key);
      expect(fixture.admission.refusals, 1);
      switch (end) {
        case 'not found':
          valueOf(await opened.inventory.removeWallet(key.id));
          expect(
            await wallet.load(),
            isA<Err<WalletRevision, SyncFailure>>().having(
              (result) => result.failure,
              'failure',
              isA<SyncNotFoundFailure>(),
            ),
          );
        case 'delete':
          fixture.revisions.delete();
          fixture.revisions.emit();
        case 'generation':
          fixture.revisions.reimport();
          fixture.revisions.emit();
        case 'revoke':
          expect(await opened.inventory.lock(), isTrue);
        case 'close':
          await fixture.projections.close();
      }
      await _flushPublication();
      await fixture.projections.settlePublication(key);
      var reads = 0;
      fixture.revisions.beforeRead = () => reads++;
      final attempts = fixture.admission.attempts;
      final released = lease.release();
      if (end == 'queued revoke and reopen') {
        final grant = opened.inventory.foregroundSession.capture();
        if (grant == null) fail('Expected the original foreground grant');
        // Revoke after release queues the drain, before it can start, then reopen.
        final revoked = Completer<bool>();
        scheduleMicrotask(() => revoked.complete(opened.inventory.lock()));
        expect(await revoked.future, isTrue);
        valueOf(await opened.inventory.resumeUnprotected());
        expect(
          opened.inventory.foregroundSession.capture(),
          allOf(isNotNull, isNot(same(grant))),
        );
      }
      await released;
      await _flushPublication();
      expect(reads, 0);
      expect(fixture.admission.attempts, attempts);
      expect(seen, [null]);
      expect(wallet.snapshot, isNull);
    });
  }

  for (final mode in [
    'explicit catalogue restore',
    'resumed wake',
    'busy metadata read',
    'same-stamp release before the refusal returns',
    'revoked in-flight restore',
    'revoked restore',
    'superseded catalogue restore',
    'closed restore',
  ]) {
    test('cold $mode handles a pending receive until writer release', () async {
      final resume = mode == 'resumed wake';
      final metadataBusy = mode == 'busy metadata read';
      final revokeInFlight = mode == 'revoked in-flight restore';
      final earlyRelease =
          mode == 'same-stamp release before the refusal returns' ||
          revokeInFlight;
      final revoked = mode == 'revoked restore' || revokeInFlight;
      final catalogueChanged = mode == 'superseded catalogue restore';
      final retired = revoked || catalogueChanged || mode == 'closed restore';
      final key = bitcoin.key;
      final funded = await fund(
        key,
        () async => fundBitcoinNativeStore(directory, bitcoin),
      );
      // The funded address is used. Issue a fresh, unused address first so
      // the early-release case can finish its receive without a new revision.
      if (earlyRelease) valueOf(await runtime.receive(key, advance: true));
      final initial = earlyRelease
          ? valueOf(await stores.revisions.read(key)).stamp
          : funded;
      final revisionReader = _GatedRevisionReader(stores.revisions);
      final counted = _CountedCatalog(catalog);
      final admission = _CountedAdmission(stores.reader.liquidAdmission);
      final reader = WalletSnapshotReader(
        documentsDirectory: directory,
        readiness: stores.reader.readiness,
        requiredSchemaVersion: stores.reader.requiredSchemaVersion,
        revisions: stores.revisions,
        liquidAdmission: admission,
      );
      final signal = catalog.walletCatalogue;
      final grant = signal?.capture();
      if (signal == null || grant == null) fail('Expected an open catalogue');
      final projections = WalletProjections(
        revisions: revisionReader,
        // Isolate the real post-release callback from revision stream delivery.
        changes: const Stream.empty(),
        source: NativeSnapshotSource(reader, counted),
        freezes: stores.freezes,
        catalogueSignal: signal,
        bindCatalogue: (stamp) {
          final binding = catalog.bindWalletCatalogue(stamp);
          return binding == null ? null : _CountedCatalog(binding, counted);
        },
      );
      addTearDown(projections.close);
      var releases = 0;
      Future<void>? releaseRefresh;
      stores.observeWrites(projections.markPendingWrite, (key) {
        releases++;
        return releaseRefresh = projections.requestFrameRefresh(key);
      });
      final wallet = walletOver(projections, key, initial.generation);
      Future<Result<WalletRevision, SyncFailure>> restore() =>
          projections.load(key, wallet.generation, catalogue: grant);
      expect(wallet.snapshot, isNull);
      expect(revisionReader.reads, 0);
      expect(counted.hydrationRequests, 0);

      final resumed = Completer<void>();
      final resumeRead = Completer<void>();
      if (resume) {
        final lease = valueOf(await stores.reader.liquidAdmission.acquire(key));
        addTearDown(lease.release);
        expect(await restore(), _busyLoad);
        await projections.settlePublication(key);
        expect(admission.refusals, 1);
        revisionReader.beforeRead = () async {
          resumed.complete();
          await resumeRead.future;
        };
        addTearDown(() {
          if (!resumeRead.isCompleted) resumeRead.complete();
        });
        await lease.release();
        await resumed.future;
      }

      heldReceive.armed = true;
      final writing = runtime.receive(key, advance: !earlyRelease);
      addTearDown(() async {
        if (!heldReceive.release.isCompleted) heldReceive.release.complete();
        await writing;
      });
      await Future.any([
        heldReceive.entered.future,
        writing.then((_) => fail('Receive did not pause inside the write')),
      ]);
      final pending = writerStore?.record(key);
      expect(pending?.state.lifecycle, WalletLifecycle.pendingWrite);
      expect(pending?.state.stamp, initial);
      expect(pending?.intent, WriteIntent.receive);
      Future<Result<WalletRevision, SyncFailure>>? inFlight;
      final returnRefusal = Completer<void>();
      if (resume) {
        resumeRead.complete();
      } else if (earlyRelease) {
        final refused = Completer<void>();
        revisionReader.beforeRead = () async {
          revisionReader.beforeRead = () async {
            // The reader has declined the pending intent; the drain has not returned Busy.
            refused.complete();
            await returnRefusal.future;
          };
        };
        addTearDown(() {
          if (!returnRefusal.isCompleted) returnRefusal.complete();
        });
        inFlight = restore();
        await refused.future;
      } else {
        if (metadataBusy) revisionReader.nextFailure = const SyncBusyFailure();
        expect(await restore(), _busyLoad);
      }
      if (!earlyRelease) await projections.settlePublication(key);
      await _flushPublication();
      expect(wallet.snapshot, isNull);
      final attemptsBeforeRelease = metadataBusy ? 0 : 1;
      expect(counted.hydrationRequests, attemptsBeforeRelease);
      expect(admission.attempts, resume ? 1 : 0);
      expect(releases, 0);

      if (revoked) {
        expect(await opened.inventory.lock(), isTrue);
        valueOf(await opened.inventory.resumeUnprotected());
        expect(signal.isCurrent(grant), isFalse);
      } else if (catalogueChanged) {
        valueOf(
          await opened.inventory.registerWallet(watchOnlyWallet('other')),
        );
        expect(signal.capture()?.grant, same(grant.grant));
        expect(signal.isCurrent(grant), isFalse);
      } else if (mode == 'closed restore') {
        await projections.close();
      }
      await _flushPublication();
      final readsBeforeRelease = revisionReader.reads;
      heldReceive.release.complete();
      final issued = valueOf(await writing);
      if (inFlight != null) {
        returnRefusal.complete();
        if (revokeInFlight) {
          expect(
            await inFlight,
            isA<Err<WalletRevision, SyncFailure>>().having(
              (result) => result.failure,
              'failure',
              isA<SyncClosedFailure>(),
            ),
          );
        } else {
          expect(await inFlight, _busyLoad);
        }
      }
      await releaseRefresh;
      await _flushPublication();
      expect(releases, 1);
      if (retired) {
        expect(revisionReader.reads, readsBeforeRelease);
        expect(counted.hydrationRequests, attemptsBeforeRelease);
        expect(wallet.snapshot, isNull);
        return;
      }
      expect(counted.hydrationRequests, attemptsBeforeRelease + 1);
      expect(revisionReader.reads, readsBeforeRelease + 1);
      final committed = valueOf(await stores.revisions.read(key)).stamp;
      expect(
        committed.revision,
        earlyRelease ? initial.revision : greaterThan(initial.revision),
      );
      expect(wallet.balances.now.revision, committed);
      expect(wallet.snapshot?.balances.totalSat, BigInt.from(54321));
      expect(wallet.snapshot?.addresses.receiveIndex, issued.index);
      expect(wallet.snapshot?.addresses.receive.last.address, issued.address);
      expect(admission.admittedStamps, [committed, committed]);
    });
  }

  test(
    'writer refresh does not resume the cold demand of an old generation',
    () async {
      final fixture = await policyFixture(cold: true);
      final key = fixture.wallet.key;
      final lease = valueOf(await stores.reader.liquidAdmission.acquire(key));
      addTearDown(lease.release);
      expect(await fixture.wallet.load(), _busyLoad);
      await fixture.projections.settlePublication(key);
      fixture.revisions.reimport();
      expect(
        valueOf(await fixture.projections.generation(key)),
        greaterThan(fixture.wallet.generation),
      );
      await lease.release();
      await fixture.projections.requestFrameRefresh(key);
      await _flushPublication();
      expect(fixture.catalog.hydrationRequests, 1);
      expect(fixture.wallet.snapshot, isNull);
    },
  );

  for (final replacesGrant in [false, true]) {
    test(
      'Payjoin reservation rejects a ${replacesGrant ? 'revoked grant' : 'changed catalogue'} at the same native revision',
      () async {
        final key = bitcoin.key;
        await fund(key, () async => fundBitcoinNativeStore(directory, bitcoin));
        final wallet = valueOf(await runtime.wallet(key));
        final signal = opened.inventory.walletCatalogue;
        final stamp = signal.capture();
        if (stamp == null) fail('Expected a catalogue stamp');
        final captured = valueOf(await committedSpendableCapture(wallet));
        final input = captured.coins.single.outpoint;

        if (replacesGrant) {
          expect(await opened.inventory.lock(), isTrue);
          valueOf(await opened.inventory.resumeUnprotected());
        } else {
          valueOf(await opened.inventory.removeWallet(liquid.id));
        }
        expect(signal.isCurrent(stamp), isFalse);
        expect(
          valueOf(await runtime.readRevision(key)).stamp,
          captured.revision,
        );
        expect(
          await runtime.reservePayjoinInputs(
            key,
            inputs: {input},
            sessionId: 'stale-catalogue',
            expectedGeneration: captured.revision.generation,
            expectedRevision: captured.revision,
            expectedCatalogue: stamp,
            persist: () async => fail('A stale capture must not persist'),
          ),
          isA<Err<void, SyncFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<SyncClosedFailure>(),
          ),
        );
      },
    );
  }

  test('runtime catalogue restore publishes after receive with no observer at release', () async {
    final key = bitcoin.key;
    final initial = await fund(
      key,
      () async => fundBitcoinNativeStore(directory, bitcoin),
    );
    final wallet = valueOf(await runtime.wallet(key));
    final grant = catalog.walletCatalogue?.capture();
    if (grant == null) fail('Expected an open catalogue');
    expect(wallet.snapshot, isNull);
    heldReceive.armed = true;
    final writing = runtime.receive(key, advance: true);
    addTearDown(() async {
      if (!heldReceive.release.isCompleted) heldReceive.release.complete();
      await writing;
    });
    await Future.any([
      heldReceive.entered.future,
      writing.then((_) => fail('Receive did not pause inside the write')),
    ]);
    expect(await runtime.loadWalletFromCatalogue(wallet, grant), _busyLoad);
    expect(wallet.snapshot, isNull);
    heldReceive.release.complete();
    final issued = valueOf(await writing);
    // Observe only after release and metadata notifications have been delivered.
    await _flushPublication();
    final snapshot = await wallet.snapshots.firstWhere(
      (value) => value != null,
    );
    expect(snapshot?.addresses.receive.last.address, issued.address);
    expect(snapshot?.balances.totalSat, BigInt.from(54321));
    expect(
      wallet.balances.now.revision?.revision,
      greaterThan(initial.revision),
    );
  });

  for (final signal in [
    'revision during exact',
    'writer release during exact',
    'writer release after exact',
    'old revision before grant replacement',
    'old writer release before grant replacement',
    'new revision after grant replacement',
    'new revision then drain-only release after grant replacement',
    'new restore after grant replacement',
  ]) {
    test(
      'cold exact with $signal preserves independent publication demand',
      () async {
        final rotatesGrant = signal.contains('grant replacement');
        final lateRelease = signal.startsWith('new revision then');
        final newSignal =
            signal == 'new revision after grant replacement' || lateRelease;
        final newRestore = signal == 'new restore after grant replacement';
        final fixture = await policyFixture(
          cold: true,
          notifyOnly: true,
          bound: rotatesGrant,
        );
        final wallet = fixture.wallet;
        final projections = fixture.projections;
        final key = wallet.key;
        final initial = fixture.revisions.state.stamp;
        final store = writerStore;
        final reader = writerReader;
        final previous = store?.record(key);
        if (store == null || reader == null || previous == null) {
          fail('Expected an initialized native store');
        }
        final index = (previous.issued ?? -1) + 1;
        final sessions = SdkWriteSessions(directory);
        final session = WriterSession.app(
          documentsDirectory: directory,
          revisions: store,
          reader: reader,
          sessions: sessions,
          catalog: catalog,
        );
        final revisionSignal =
            signal == 'revision during exact' ||
            (rotatesGrant &&
                signal != 'old writer release before grant replacement');
        final idleRelease = signal == 'writer release after exact';
        final writerSignal = !revisionSignal || lateRelease;
        Future<void>? releaseRefresh;
        var releases = 0;
        if (writerSignal) {
          store.onWriteReleased = (key) {
            releases++;
            releaseRefresh = projections.requestFrameRefresh(key);
          };
        }

        final committed = Completer<({WalletRevision stamp, String address})>();
        final releaseWriter = Completer<void>();
        final writing = session.run(
          key,
          initial.generation,
          WriteIntent.receive,
          () async {
            store.begin(key, WriteIntent.receive);
            final native = await sessions.open(bitcoin, create: false);
            try {
              final address = await native.address(index);
              store.reserveReceive(key, index);
              await native.revealAndPersist(index);
              final stamp = session.finish(key, issued: index);
              committed.complete((stamp: stamp, address: address));
              await releaseWriter.future;
              return WriterCommitted(stamp);
            } finally {
              native.close();
            }
          },
        );
        addTearDown(() async {
          if (!releaseWriter.isCompleted) releaseWriter.complete();
          await writing;
        });
        final next = await Future.any([
          committed.future,
          writing.then(
            (_) => fail('The writer did not retain its lease after commit'),
          ),
        ]);
        fixture.revisions.state = valueOf(await stores.revisions.read(key));
        expect(fixture.revisions.state.stamp, next.stamp);
        expect(next.stamp.revision, greaterThan(initial.revision));
        expect(fixture.revisions.state.lifecycle, WalletLifecycle.active);
        expect(wallet.snapshot, isNull);

        final reads = <WalletRevision>[];
        fixture.revisions.beforeRead = () =>
            reads.add(fixture.revisions.state.stamp);
        final refused = Completer<void>();
        final returnBusy = Completer<void>();
        addTearDown(() {
          if (!returnBusy.isCompleted) returnBusy.complete();
        });
        fixture.admission.beforeBusyResult = () async {
          refused.complete();
          await returnBusy.future;
        };
        final exact = projections
            .exact(key, wallet.generation)
            .then(
              (result) => expect(
                result,
                isA<Err<MappedWalletSnapshot, SyncFailure>>().having(
                  (failure) => failure.failure,
                  'failure',
                  rotatesGrant
                      ? isA<SyncClosedFailure>()
                      : isA<SyncBusyFailure>(),
                ),
              ),
            );
        await refused.future;
        expect(reads, [next.stamp]);
        expect(fixture.catalog.hydrationRequests, 1);
        expect(fixture.admission.refusals, 1);
        expect(wallet.snapshot, isNull);

        if (revisionSignal) {
          fixture.revisions.emit();
          await _flushPublication();
        }
        if (idleRelease) {
          returnBusy.complete();
          await exact;
          await projections.settlePublication(key);
        }
        if (!lateRelease) {
          releaseWriter.complete();
          expect(valueOf(await writing).revision, next.stamp);
        }
        final seen = <WalletSnapshot?>[];
        Future<Result<WalletRevision, SyncFailure>>? replacementLoad;
        if (rotatesGrant) {
          // The old signal was accepted with no listener. Adding one cannot retarget it.
          final observer = wallet.snapshots.listen(seen.add);
          addTearDown(observer.cancel);
          await _flushPublication();
          expect(seen, [null]);
          expect(reads, [next.stamp]);
          final old = catalog.walletCatalogue?.capture();
          if (old == null) fail('Expected the exact call’s original grant');
          expect(await opened.inventory.lock(), isTrue);
          valueOf(await opened.inventory.resumeUnprotected());
          final latest = catalog.walletCatalogue?.capture();
          if (latest == null) fail('Expected a replacement grant');
          expect(latest.grant, isNot(same(old.grant)));
          await _flushPublication();
          if (newSignal) {
            fixture.revisions.emit();
            await _flushPublication();
          }
          if (lateRelease) {
            // A later writer pulse has only the G0 drain as its authority.
            // It must not overwrite the independent G1 revision signal.
            await observer.cancel();
            releaseWriter.complete();
            expect(valueOf(await writing).revision, next.stamp);
          }
          if (newRestore) {
            replacementLoad = projections.load(
              key,
              wallet.generation,
              catalogue: latest,
            );
          }
        }
        if (!idleRelease) {
          returnBusy.complete();
          await exact;
        }
        if (replacementLoad != null) {
          expect(valueOf(await replacementLoad), next.stamp);
        }
        await releaseRefresh;
        await projections.settlePublication(key);
        await _flushPublication();
        expect(releases, writerSignal ? 1 : 0);
        final obsolete = rotatesGrant && !newSignal && !newRestore;
        expect(
          fixture.catalog.hydrationRequests,
          idleRelease || obsolete ? 1 : 2,
        );
        if (idleRelease) {
          expect(reads, [next.stamp, next.stamp]);
          expect(wallet.snapshot, isNull);
          addTearDown(wallet.snapshots.listen(seen.add).cancel);
          await _flushPublication();
          expect(seen, [null]);
          expect(reads, [next.stamp, next.stamp]);
          expect(fixture.catalog.hydrationRequests, 1);
        } else if (obsolete) {
          expect(reads, [next.stamp]);
          expect(fixture.admission.attempts, 1);
          expect(seen, [null]);
          expect(wallet.snapshot, isNull);
        } else {
          expect(reads, [
            next.stamp,
            if (!rotatesGrant) next.stamp,
            next.stamp,
          ]);
          expect(wallet.balances.now.revision, next.stamp);
          expect(wallet.snapshot?.addresses.receiveIndex, index);
          expect(wallet.snapshot?.addresses.receive.last.address, next.address);
          expect(fixture.admission.admittedStamps, [next.stamp, next.stamp]);
        }
      },
    );
  }

  Future<void> continuity({
    required WalletKey key,
    required BigInt expectedTotal,
    required Future<void> Function() fundNative,
  }) async {
    final stamp = await fund(key, fundNative);
    final wallet = valueOf(await runtime.wallet(key));
    expect(wallet.generation, stamp.generation);

    // A complete frame is published from the funded native store first.
    expect(valueOf(await wallet.load()), stamp);
    final published = wallet.balances.now;
    expect(published.status, ValueStatus.ready);
    expect(published.revision, stamp);
    expect(published.data?.totalSat, expectedTotal);
    final publishedHistory = wallet.history.now;
    expect(publishedHistory.status, ValueStatus.ready);
    expect(publishedHistory.data?.length, greaterThan(0));
    final publishedBook = wallet.addresses.book.now;
    expect(publishedBook.status, ValueStatus.ready);
    expect(publishedBook.data?.receive, isNotEmpty);
    final publishedAddress = wallet.addresses.at(0).now;
    expect(publishedAddress.status, ValueStatus.ready);
    expect(publishedAddress.data?.index, 0);

    // A real writer session takes the wallet for a sync and suspends inside
    // the native step, after the durable intent and the writer lease.
    final suspended = _HeldSync();
    held = suspended;
    final session = WriterSession.app(
      documentsDirectory: directory,
      revisions: writerStore ?? (throw StateError('No revision store')),
      reader: writerReader ?? (throw StateError('No revision reader')),
      sessions: SdkWriteSessions(directory),
      catalog: catalog,
      diagnostics: (_, _) {},
      reportFailures: false,
    );
    final pending = session.sync(
      key,
      expectedGeneration: stamp.generation,
      operation: suspended,
    );
    pendingSync = pending;
    await suspended.entered.future;

    // The intent is durable at the committed stamp and the lease is held.
    final store = writerStore ?? (throw StateError('No revision store'));
    final heldRecord = store.record(key);
    expect(heldRecord?.intent, WriteIntent.sync);
    expect(heldRecord?.state.lifecycle, WalletLifecycle.pendingWrite);
    expect(heldRecord?.state.stamp, stamp);
    expect(stores.admitSyncFrame(stamp), isTrue);
    expect(
      await WriterLock.acquireWriter(directory, key, diagnostics: _lease()),
      isA<Err<WriterLock, SyncFailure>>().having(
        (error) => error.failure,
        'failure',
        isA<SyncBusyFailure>(),
      ),
    );

    // An ordinary load keeps the published frame: same data, same stamp,
    // stale, while the writer is still suspended with the lease held.
    expect(valueOf(await wallet.load()), stamp);
    final balances = wallet.balances.now;
    expect(balances.status, ValueStatus.stale);
    expect(balances.revision, stamp);
    expect(balances.data?.totalSat, expectedTotal);
    expect(balances.data, same(published.data));
    final history = wallet.history.now;
    expect(history.status, ValueStatus.stale);
    expect(history.revision, stamp);
    expect(history.data?.length, greaterThan(0));
    expect(history.data, same(publishedHistory.data));
    final book = wallet.addresses.book.now;
    expect(book.status, ValueStatus.stale);
    expect(book.revision, stamp);
    expect(book.data?.receive, isNotEmpty);
    expect(book.data, same(publishedBook.data));
    final address = wallet.addresses.at(0).now;
    expect(address.status, ValueStatus.stale);
    expect(address.revision, stamp);
    expect(address.data?.index, 0);
    expect(address.data, same(publishedAddress.data));
    expect(suspended.release.isCompleted, isFalse);

    // Exact ownership is not served from the retained frame.
    expect(
      await committedOwnership(wallet),
      isA<Err<OwnershipIndex, SyncFailure>>().having(
        (error) => error.failure,
        'failure',
        isA<SyncBusyFailure>(),
      ),
    );

    // Observe before release: neither the worker's unchanged stamp nor a final
    // metadata reread is a new public value. Local state refresh must request the
    // source reread that makes the held funded snapshot ready again.
    final refreshed = wallet.balances.stream.firstWhere(
      (value) => value.status == ValueStatus.ready && value.revision == stamp,
    );
    suspended.release.complete();
    final outcome = valueOf(await pending);
    expect(outcome, isA<WriterUnchanged>());
    expect(outcome.revision, stamp);
    final settledRecord = store.record(key);
    expect(settledRecord?.intent, isNull);
    expect(settledRecord?.state.lifecycle, WalletLifecycle.active);
    expect(settledRecord?.state.stamp, stamp);
    expect(settledRecord?.state.syncFailed, isFalse);
    valueOf(
      await WriterLock.acquireWriter(directory, key, diagnostics: _lease()),
    ).release();

    expect(await runtime.refreshLocalState(key), isA<Ok<void, SyncFailure>>());
    await refreshed.timeout(const Duration(seconds: 5));
    final settled = wallet.balances.now;
    expect(settled.status, ValueStatus.ready);
    expect(settled.revision, stamp);
    expect(settled.data?.totalSat, expectedTotal);
    final settledHistory = wallet.history.now;
    expect(settledHistory.status, ValueStatus.ready);
    expect(settledHistory.data?.length, greaterThan(0));
    final settledBook = wallet.addresses.book.now;
    expect(settledBook.status, ValueStatus.ready);
    expect(settledBook.data?.receive, isNotEmpty);
    final settledAddress = wallet.addresses.at(0).now;
    expect(settledAddress.status, ValueStatus.ready);
    expect(settledAddress.data?.index, 0);
  }

  test(
    'bitcoin keeps a funded frame while a real writer holds a sync',
    () async {
      await continuity(
        key: bitcoin.key,
        expectedTotal: BigInt.from(54321),
        fundNative: () async => fundBitcoinNativeStore(directory, bitcoin),
      );
    },
  );

  test(
    'final native admission refuses a writer even at an unchanged active stamp',
    () async {
      final key = bitcoin.key;
      final stamp = await fund(
        key,
        () async => fundBitcoinNativeStore(directory, bitcoin),
      );
      final source = NativeSnapshotSource(stores.reader, catalog);
      final mapped = valueOf(await source.loadFenced(key, null, null));
      expect(mapped.loaded.snapshot.revision, stamp);

      final lease = valueOf(
        WriterLock.acquire(directory, key, diagnostics: _lease()),
      );
      var publications = 0;
      try {
        expect(
          await mapped.fence((state) {
            publications++;
            return Ok((snapshot: mapped.loaded.snapshot, exact: true));
          }),
          isA<Err>().having(
            (error) => error.failure,
            'failure',
            isA<SyncBusyFailure>(),
          ),
        );
        expect(publications, 0);
      } finally {
        lease.release();
      }
      expect(
        await mapped.fence((state) {
          expect(state.lifecycle, WalletLifecycle.active);
          expect(state.stamp, stamp);
          publications++;
          return Ok((snapshot: mapped.loaded.snapshot, exact: true));
        }),
        isA<Ok>(),
      );
      expect(publications, 1);
    },
  );

  for (final nativeChange in [true, false]) {
    test(
      'native unfreeze release restores ${nativeChange ? 'the committed coin' : 'the same stamp'} after a busy refresh',
      () async {
        final key = bitcoin.key;
        await fund(key, () async => fundBitcoinNativeStore(directory, bitcoin));
        final wallet = valueOf(await runtime.wallet(key));
        valueOf(await wallet.load());
        final coin = (await wallet.coins.all.stream.firstWhere(
          (value) => value.status == ValueStatus.ready,
        )).data?.single;
        if (coin == null) fail('Expected funded coin');
        if (nativeChange) {
          valueOf(await wallet.coins.freeze(coin.outpoint));
          // Establish the frozen publication before testing unfreeze.
          valueOf(await wallet.load());
          expect(wallet.coins.all.now.data?.single.frozen, isTrue);
        }
        final prior = wallet.coins.all.now.revision;
        final unfreezing = wallet.coins.unfreeze(coin.outpoint);
        await labels.entered.future;
        final committed = valueOf(await stores.revisions.read(key)).stamp;
        final ready = wallet.coins.all.stream.firstWhere(
          (value) =>
              value.status == ValueStatus.ready &&
              value.revision == committed &&
              value.data?.single.frozen == false,
        );
        try {
          expect(committed == prior, !nativeChange);
          final attempt = WriterLock.acquire(
            directory,
            key,
            diagnostics: _lease(),
          );
          if (attempt case Ok(:final value)) value.release();
          expect(
            attempt,
            isA<Err<WriterLock, SyncFailure>>().having(
              (error) => error.failure,
              'failure',
              isA<SyncBusyFailure>(),
            ),
          );
          // Deliver the last invalidation and await its attempted load while
          // Labels still holds up the writer, even though metadata is active.
          valueOf(await runtime.refreshLocalState(key));
          expect(
            await committedOwnership(wallet),
            isA<Err<OwnershipIndex, SyncFailure>>().having(
              (error) => error.failure,
              'failure',
              isA<SyncBusyFailure>(),
            ),
          );
          expect(wallet.coins.all.now.status, ValueStatus.stale);
          expect(wallet.coins.all.now.revision, prior);
        } finally {
          labels.release.complete();
          expect(await unfreezing, isA<Ok<PolicyRevision, SyncFailure>>());
        }
        expect(
          (await ready.timeout(const Duration(seconds: 3))).revision,
          committed,
        );
        expect(wallet.coins.spendable.now.data?.single.outpoint, coin.outpoint);
      },
    );
  }

  test(
    'an idempotent native freeze restores ready at the same stamp',
    () async {
      final key = bitcoin.key;
      await fund(key, () async => fundBitcoinNativeStore(directory, bitcoin));
      final wallet = valueOf(await runtime.wallet(key));
      valueOf(await wallet.load());
      final coin = (await wallet.coins.all.stream.firstWhere(
        (value) => value.status == ValueStatus.ready,
      )).data?.single;
      if (coin == null) fail('Expected funded coin');
      valueOf(await wallet.coins.freeze(coin.outpoint));
      final stamp = valueOf(await wallet.load());
      final readyAgain = wallet.coins.all.stream
          .skipWhile((value) => value.status != ValueStatus.stale)
          .firstWhere((value) => value.status == ValueStatus.ready);
      valueOf(await wallet.coins.freeze(coin.outpoint));
      expect(valueOf(await stores.revisions.read(key)).stamp, stamp);
      final ready = await readyAgain.timeout(const Duration(seconds: 3));
      expect(ready.revision, stamp);
      expect(ready.data?.single.frozen, isTrue);
    },
  );

  test(
    'a commit observed before writer release rebuilds after release',
    () async {
      final key = bitcoin.key;
      final stamp = await fund(
        key,
        () async => fundBitcoinNativeStore(directory, bitcoin),
      );
      final wallet = valueOf(await runtime.wallet(key));
      expect(valueOf(await wallet.load()), stamp);

      // Use the actual foreground session and lock. Hold the writer after
      // finish has notified its reader, as can happen during reconciliation.
      final store = (stores.writer as NativeWalletWriterRepository).revisions;
      final session = WriterSession.app(
        documentsDirectory: directory,
        revisions: store,
        reader: stores.revisions as SqliteWalletRevisionReader,
        sessions: SdkWriteSessions(directory),
        catalog: catalog,
      );
      final committed = Completer<WalletRevision>();
      final release = Completer<void>();
      final writing = session.run(
        key,
        stamp.generation,
        WriteIntent.receive,
        () async {
          store.begin(key, WriteIntent.receive);
          final next = session.finish(key);
          committed.complete(next);
          await release.future;
          return WriterCommitted(next);
        },
      );
      final next = await committed.future;
      final ready = wallet.balances.stream.firstWhere(
        (value) => value.status == ValueStatus.ready && value.revision == next,
      );
      try {
        // The old metadata notification has already reached the drain. No
        // snapshot at the new stamp may escape while the writer holds the lock.
        expect(
          await committedOwnership(wallet),
          isA<Err<OwnershipIndex, SyncFailure>>().having(
            (error) => error.failure,
            'failure',
            isA<SyncBusyFailure>(),
          ),
        );
        expect(wallet.balances.now.revision, isNot(next));
      } finally {
        release.complete();
        expect(await writing, isA<Ok<WriterCommitted, SyncFailure>>());
      }
      expect((await ready.timeout(const Duration(seconds: 5))).revision, next);
    },
  );

  test(
    'a local no-op writer restores a blocked frame without a public revision',
    () async {
      final key = bitcoin.key;
      final stamp = await fund(
        key,
        () async => fundBitcoinNativeStore(directory, bitcoin),
      );
      final wallet = valueOf(await runtime.wallet(key));
      expect(valueOf(await wallet.load()), stamp);
      expect(wallet.balances.now.status, ValueStatus.ready);

      final publicRevisions = <WalletRevision>[];
      final revisionSubscription = runtime.changes.stream
          .where((state) => state.stamp.key == key)
          .listen((state) => publicRevisions.add(state.stamp));
      addTearDown(revisionSubscription.cancel);
      var sawBlocked = false;
      final recovered = Completer<WalletBalances>();
      final balanceSubscription = wallet.balances.stream.listen((value) {
        if (value.status == ValueStatus.stale) sawBlocked = true;
        if (sawBlocked &&
            value.status == ValueStatus.ready &&
            !recovered.isCompleted) {
          recovered.complete(value);
        }
      });
      addTearDown(balanceSubscription.cancel);

      // Adoption opens the native store under a load intent, just like a
      // spend build. The local admission callback retains it as stale.
      final outcome = valueOf(
        await stores.writer.create(key, expectedGeneration: stamp.generation),
      );
      expect(outcome, isA<WriterUnchanged>());
      expect(outcome.revision, stamp);
      final restored = await recovered.future.timeout(
        const Duration(seconds: 5),
      );
      expect(restored.revision, stamp);
      expect(restored.data?.totalSat, BigInt.from(54321));
      expect(publicRevisions, isEmpty);

      final next = valueOf(
        await stores.writer.receive(
          key,
          expectedGeneration: stamp.generation,
          advance: true,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(next.revision.revision, greaterThan(stamp.revision));
      expect(publicRevisions, [next.revision]);
    },
  );

  test(
    'a missing Liquid cache is not created by open and rebuild needs sync',
    () async {
      valueOf(await runtime.initialize());
      final issued = valueOf(await runtime.receive(liquid, advance: true));
      expect(issued.index, greaterThan(0));
      final descriptor = valueOf(await catalog.find(liquid));
      final metadata =
          (stores.writer as NativeWalletWriterRepository).revisions;
      final before = metadata.record(liquid) ?? fail('Missing Liquid revision');
      final cache = before.liquidCachePath ?? fail('Missing cache witness');
      final root = Directory(nativeWalletStoragePath(directory, liquid));
      final canonical = Directory('${root.path}/$cache');
      await canonical.delete(recursive: true);
      expect(root.existsSync(), isTrue);

      await expectLater(
        SdkWriteSessions(directory)
            .open(descriptor, create: false)
            .then((session) => session.close()),
        throwsA(isA<NativeStoreMissing>()),
      );
      expect(canonical.existsSync(), isFalse);
      expect(metadata.record(liquid)?.state.stamp, before.state.stamp);

      valueOf(
        await stores.writer.create(
          liquid,
          expectedGeneration: before.state.stamp.generation,
          existingOnly: true,
        ),
      );
      expect(canonical.existsSync(), isTrue);
      final rebuilt =
          metadata.record(liquid) ?? fail('Missing rebuilt revision');
      expect(rebuilt.issued, issued.index);
      expect(rebuilt.needsSync, isTrue);
      expect(rebuilt.intent, isNull);
      final wallet = valueOf(await runtime.wallet(liquid));
      expect(
        await wallet.load(),
        isA<Err<WalletRevision, SyncFailure>>().having(
          (error) => error.failure,
          'failure',
          isA<SyncNeedsRepairFailure>(),
        ),
      );
      expect(wallet.balances.now.data, isNull);
      expect(wallet.history.now.data, isNull);
    },
  );

  test(
    'busy provisioning keeps warm handles but does not admit a load',
    () async {
      valueOf(await runtime.initialize());
      final wallet = valueOf(await runtime.wallet(bitcoin.key));
      final catalogue = catalog.walletCatalogue?.capture();
      if (catalogue == null) throw StateError('Expected an open catalogue');
      // The handle loads while its key is available.
      expect(
        await runtime.loadWalletFromCatalogue(wallet, catalogue),
        isA<Ok<WalletRevision, SyncFailure>>(),
      );

      // A pass that cannot take the writer lease leaves the known generation
      // observable without admitting a reread through the held lease.
      final lease = valueOf(
        await WriterLock.acquireWriter(
          directory,
          bitcoin.key,
          diagnostics: _lease(),
        ),
      );
      try {
        valueOf(await runtime.resumeProvisioning());
        final observing = valueOf(await runtime.wallet(bitcoin.key));
        expect(observing.generation, wallet.generation);
        expect(
          await runtime.loadWalletFromCatalogue(wallet, catalogue),
          isA<Err<WalletRevision, SyncFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<SyncBusyFailure>(),
          ),
        );
      } finally {
        lease.release();
      }

      // Availability does not require replaying the provisioning pass.
      expect(
        await runtime.loadWalletFromCatalogue(wallet, catalogue),
        isA<Ok<WalletRevision, SyncFailure>>(),
      );
    },
  );

  test(
    'catalogue loading refuses a handle from another native runtime',
    () async {
      valueOf(await runtime.initialize());
      final foreign = WalletNativeRuntime.open(
        catalog: catalog,
        reserved: const NoReservedAddresses(),
        inputReservations: NoInputReservations(),
        deleteCatalogEntry: SecretsWalletCatalog.removal(opened.inventory),
        sync: ElectrumSync(
          connections: connections,
          documentsDirectory: () async => throw StateError('Unexpected sync'),
          readRevision: (_) async => throw StateError('Unexpected sync'),
        ),
        documentsDirectory: () async => '${temp.path}/foreign',
        freezes: MemoryFreezeStore(),
        connections: connections,
      );
      addTearDown(() => foreign.close());
      valueOf(await foreign.initialize());
      final handle = valueOf(await foreign.wallet(bitcoin.key));
      final stamp = catalog.walletCatalogue?.capture();
      if (stamp == null) throw StateError('Expected an open catalogue');

      expect(
        await runtime.loadWalletFromCatalogue(handle, stamp),
        isA<Err<WalletRevision, SyncFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<SyncClosedFailure>(),
        ),
      );
      expect(handle.balances.now.status, ValueStatus.notLoaded);
      expect(
        await foreign.loadWalletFromCatalogue(handle, stamp),
        isA<Ok<WalletRevision, SyncFailure>>(),
      );
    },
  );

  test(
    'liquid keeps a funded frame while a real writer holds a sync',
    () async {
      await continuity(
        key: liquid,
        expectedTotal: BigInt.from(12345),
        fundNative: () async {
          final update = File(
            '${nativeWalletStoragePath(directory, liquid)}/'
            '${liquidFixture['path']}',
          );
          await update.parent.create(recursive: true);
          await update.writeAsBytes(
            base64Decode(liquidFixture['update'] as String),
          );
        },
      );
    },
  );
}
