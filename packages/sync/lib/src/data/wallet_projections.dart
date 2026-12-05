import 'dart:async';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart'
    show WalletCatalogueSignal, WalletCatalogueStamp;

import '../domain/coin_freezes.dart';
import '../domain/observed.dart';
import '../domain/ports/wallet_revision_reader_port.dart';
import '../domain/ports/wallet_catalog_port.dart';
import '../domain/sync_failure.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import '../domain/wallet_values.dart';
import 'freeze_authority.dart';

/// Everything one revision of a wallet publishes, mapped once from the native
/// handle and reused for every status that revision is later published with.
/// Never exported: consumers see projections of it.
final class WalletSnapshotData {
  final WalletRevision revision;
  final Balances balances;
  final CoinList coins;
  final ChainTransactionList transactions;
  final AddressBook addresses;

  /// The durable BDK freezes at this revision, independently of Labels.
  final Set<Outpoint> nativeFreezeLocks;

  /// Null for Liquid, whose index LWK does not expose.
  final OwnershipIndex? ownership;

  const WalletSnapshotData({
    required this.revision,
    required this.balances,
    required this.coins,
    required this.transactions,
    required this.addresses,
    required this.ownership,
    this.nativeFreezeLocks = const {},
  });

  CoinList coinsWithFreezes(Set<Outpoint> labelled) =>
      coins.withFrozen({...nativeFreezeLocks, ...labelled});
}

/// One publication: the mapped [data] of a revision and its status. A status
/// change at the same revision keeps the same data.
final class WalletSnapshot {
  final WalletSnapshotData data;
  final bool stale;

  const WalletSnapshot(this.data, {required this.stale});

  WalletRevision get revision => data.revision;
  Balances get balances => data.balances;
  CoinList get coins => data.coins;
  ChainTransactionList get transactions => data.transactions;
  AddressBook get addresses => data.addresses;
  OwnershipIndex? get ownership => data.ownership;
}

/// A loaded snapshot and whether the reader admitted it as the committed
/// revision. A cache served while the writer held the wallet is not admitted.
typedef LoadedSnapshot = ({WalletSnapshot snapshot, bool admitted});

/// Hydrates and maps a wallet without network access. Implementations reuse
/// [current]'s data when its revision is unchanged, so a revision is mapped
/// at most once; they return [current] itself when its staleness is
/// unchanged too.
abstract interface class SnapshotSource {
  Future<Result<LoadedSnapshot, SyncFailure>> load(
    WalletKey key,
    WalletSnapshot? current,
  );

  Future<Result<DerivedAddress, SyncFailure>> derive(
    WalletKey key,
    Keychain keychain,
    int index,
  );
}

/// A source whose snapshot mapping can be performed against an exact catalogue.
abstract interface class CatalogueSnapshotSource implements SnapshotSource {
  Future<Result<LoadedSnapshot, SyncFailure>> loadFrom(
    WalletKey key,
    WalletSnapshot? current,
    WalletCatalogPort catalog,
  );
}

bool _sameCatalogue(WalletCatalogueStamp? a, WalletCatalogueStamp b) =>
    a != null && identical(a.grant, b.grant) && a.generation == b.generation;

/// The published values of every wallet in this isolate.
///
/// A slot holds one immutable snapshot. Publication builds the whole snapshot, then
/// assigns the slot's pointer once, then notifies: every `now` read without
/// an await in between sees the same snapshot.
///
/// Who republishes after a commit made elsewhere: the revision reader emits on
/// [changes] whenever a read finds a new state, and the foreground calls it
/// after every worker outcome (`WalletNativeRuntime.refresh`). A change for a
/// wallet that has a snapshot or subscribers schedules a reload here.
final class WalletProjections {
  final WalletRevisionReaderPort _revisions;
  final SnapshotSource _source;
  final FreezePolicy freezes;
  final _slots = <WalletKey, _Slot>{};
  final WalletCatalogueSignal? catalogueSignal;
  final WalletCatalogPort? Function(WalletCatalogueStamp)? bindCatalogue;

  /// Whether a sync currently holds [WalletRevision]'s exact stamp. Only the
  /// foreground revision store can answer this without exposing writer intents
  /// through the public revision reader port.
  final bool Function(WalletRevision)? admitSyncFrame;

  /// Rechecks whether a pending notification blocks an existing publication.
  final bool Function(WalletRevision)? blocksPublishedFrame;
  final _pendingReads = <Future<void>>{};
  late final StreamSubscription<WalletRevisionState> _subscription;
  late final StreamSubscription<void> _freezeSubscription;
  bool _closed = false;
  Future<void>? _closing;

  WalletProjections({
    required this._revisions,
    required Stream<WalletRevisionState> changes,
    required this._source,
    required this.freezes,
    this.catalogueSignal,
    this.bindCatalogue,
    this.admitSyncFrame,
    this.blocksPublishedFrame,
  }) {
    _subscription = changes.listen(_changed);
    // A freeze change republishes coins without reloading any wallet.
    _freezeSubscription = freezes.changes.listen((_) {
      if (_closed) return;
      for (final slot in _slots.values.toList()) {
        slot.notify();
      }
    });
  }

  bool get isClosed => _closed;

  _Slot _slot(WalletKey key) => _slots.putIfAbsent(key, _Slot.new);

  /// The active generation of [key], from revision metadata only.
  Future<Result<int, SyncFailure>> generation(WalletKey key) async {
    if (_closed) return const Err(SyncClosedFailure());
    final result = await _trackRead(_revisions.read(key));
    if (_closed) return const Err(SyncClosedFailure());
    return switch (result) {
      Ok(:final value) when value.lifecycle == WalletLifecycle.deleted =>
        const Err(SyncNotFoundFailure()),
      Ok(:final value) => Ok(value.stamp.generation),
      Err(:final failure) => Err(failure),
    };
  }

  // Generation reads and address derivations run outside the per-wallet queue.
  Future<T> _trackRead<T>(Future<T> read) {
    late final Future<void> settled;
    void forget() {
      _pendingReads.remove(settled);
    }

    settled = read.then<void>(
      (_) => forget(),
      onError: (Object _, StackTrace _) => forget(),
    );
    _pendingReads.add(settled);
    return read;
  }

  /// Loads the snapshot at the latest committed revision, without network.
  /// Calls for one wallet run one after the other.
  Future<Result<WalletRevision, SyncFailure>> load(
    WalletKey key,
    int generation, {
    WalletCatalogueStamp? catalogue,
  }) async => switch (await _enqueue(key, generation, catalogue: catalogue)) {
    Ok(:final value) => Ok(value.snapshot.revision),
    Err(:final failure) => Err(failure),
  };

  /// Repairs [key]'s published snapshot after work that may have moved the
  /// committed revision without publishing it — typically a sync worker
  /// returning.
  ///
  /// A same-stamp resolution reproduces the state already published, so the
  /// revision stream stays silent. A load that races with such a resolution
  /// also requests a refresh when it publishes a fallback. Only a source
  /// read can restore `ready`; metadata alone does not promote a snapshot.
  ///
  /// The pass runs after the work already queued for [key]. Requests made while
  /// it runs coalesce into one further pass of the same drain; every caller's
  /// future completes when the drain stops. A refresh is best effort: it never
  /// reports a failure.
  @internal
  Future<void> requestFrameRefresh(WalletKey key) {
    if (_closed) return Future.value();
    final slot = _slots[key];
    // Nothing was ever published for this wallet here: a snapshot is only created
    // by a load, so there is nothing to repair and no slot to create.
    if (slot == null) return Future.value();
    final catalogue = catalogueSignal?.capture();
    if (catalogueSignal != null && catalogue == null) return Future.value();
    return _queueFrameRefresh(key, slot, catalogue);
  }

  Future<void> _queueFrameRefresh(
    WalletKey key,
    _Slot slot,
    WalletCatalogueStamp? catalogue,
  ) {
    slot.refreshRequest = (catalogue: catalogue);
    final settled = slot.refreshSettled ??= Completer<void>();
    if (slot.refreshing) {
      // The pass in flight may have read metadata before this request: ask for
      // one more pass of it rather than queueing a second drain behind it.
      return settled.future;
    }
    slot.refreshing = true;
    final run = slot.tail.then((_) => _refreshFrames(key, slot));
    slot.tail = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  Future<void> _refreshFrames(WalletKey key, _Slot slot) async {
    try {
      while (!_closed) {
        final request = slot.refreshRequest;
        if (request == null) break;
        slot.refreshRequest = null;
        await _refreshFrame(key, slot, request.catalogue);
      }
    } on Object {
      // A refresh serves a worker outcome after the fact: a failure here says
      // nothing about the commit and must leave the published snapshot as it is.
    } finally {
      slot.refreshing = false;
      slot.refreshRequest = null;
      final settled = slot.refreshSettled;
      slot.refreshSettled = null;
      settled?.complete();
    }
  }

  Future<void> _refreshFrame(
    WalletKey key,
    _Slot slot,
    WalletCatalogueStamp? catalogue,
  ) async {
    bool currentCatalogue() =>
        !_closed &&
        (catalogue == null || catalogueSignal?.isCurrent(catalogue) == true);
    if (!currentCatalogue()) return;
    final bound = catalogue == null ? null : bindCatalogue?.call(catalogue);
    if (catalogue != null && bound == null) return;
    final snapshot = slot.snapshot;
    // As on the revision stream: no snapshot and no one watching means no work.
    if (snapshot == null && slot.listeners.isEmpty) return;
    final WalletRevisionState initial;
    switch (await _revisions.read(key)) {
      case Err():
        // An unreadable or missing record proves nothing about the snapshot.
        return;
      case Ok(:final value):
        initial = value;
    }
    if (!currentCatalogue()) return;
    if (initial.lifecycle == WalletLifecycle.pendingWrite) {
      discardBlockedFrame(key);
      return;
    }
    // Only an active wallet has a committed revision to publish.
    if (initial.lifecycle != WalletLifecycle.active) return;
    // The committed state is the one already published: nothing to repair.
    // Same predicate as the revision stream.
    if (snapshot != null &&
        snapshot.revision == initial.stamp &&
        snapshot.stale == initial.syncFailed) {
      return;
    }
    final epoch = slot.epoch;
    final LoadedSnapshot loaded;
    final current =
        catalogue == null || _sameCatalogue(slot.snapshotCatalogue, catalogue)
        ? snapshot
        : null;
    final source = _source;
    switch (bound != null && source is CatalogueSnapshotSource
        ? await source.loadFrom(key, current, bound)
        : await source.load(key, current)) {
      case Err():
        // Busy or failed reads are not evidence that the commit changed, and
        // never invalidate or clear the snapshot already published.
        return;
      case Ok(:final value):
        loaded = value;
    }
    if (!currentCatalogue()) return;
    // A cache served while a writer held the wallet proves nothing, and a
    // snapshot for another generation is not this wallet's revision.
    if (!loaded.admitted ||
        loaded.snapshot.revision.key != key ||
        loaded.snapshot.revision.generation != initial.stamp.generation) {
      return;
    }
    final next = loaded.snapshot;
    final WalletRevisionState committed;
    switch (await _revisions.read(key)) {
      case Err():
        return;
      case Ok(:final value):
        committed = value;
    }
    if (!currentCatalogue()) return;
    // Publishing claims this is the committed revision, so it must still be
    // that revision, active, and not deleted or re-imported meanwhile.
    if (committed.lifecycle != WalletLifecycle.active ||
        committed.stamp != next.revision ||
        slot.epoch != epoch) {
      return;
    }
    slot.snapshotCatalogue = catalogue;
    if (!identical(next, slot.snapshot)) _publish(key, slot, next);
  }

  Future<Result<({WalletSnapshot snapshot, bool exact}), SyncFailure>> _enqueue(
    WalletKey key,
    int generation, {
    WalletCatalogueStamp? catalogue,
  }) {
    if (_closed) return Future.value(const Err(SyncClosedFailure()));
    final signal = catalogueSignal;
    final stamp = catalogue ?? signal?.capture();
    final bound = stamp == null ? null : bindCatalogue?.call(stamp);
    if (signal != null && bound == null) {
      return Future.value(const Err(SyncClosedFailure()));
    }
    final slot = _slot(key);
    final run = slot.tail.then(
      (_) => _load(key, slot, generation, stamp, bound),
    );
    slot.tail = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  Future<Result<({WalletSnapshot snapshot, bool exact}), SyncFailure>> _load(
    WalletKey key,
    _Slot slot,
    int generation,
    WalletCatalogueStamp? catalogue,
    WalletCatalogPort? bound,
  ) async {
    bool currentCatalogue() =>
        !_closed &&
        (catalogue == null || catalogueSignal?.isCurrent(catalogue) == true);
    if (!currentCatalogue()) return const Err(SyncClosedFailure());
    // A delete or re-import seen while this load runs invalidates it.
    final epoch = slot.epoch;
    final state = await _revisions.read(key);
    if (!currentCatalogue()) return const Err(SyncClosedFailure());
    final WalletRevisionState initial;
    switch (state) {
      case Err(:final failure):
        if (failure is SyncNotFoundFailure) _fail(key, slot, failure);
        return Err(failure);
      case Ok(:final value):
        if (value.lifecycle == WalletLifecycle.deleted) {
          _fail(key, slot, const SyncNotFoundFailure());
          return const Err(SyncNotFoundFailure());
        }
        if (value.stamp.generation != generation) {
          return const Err(SyncNotFoundFailure());
        }
        initial = value;
    }
    final prior = slot.snapshot;
    final current =
        prior?.revision.generation == generation &&
            (catalogue == null ||
                _sameCatalogue(slot.snapshotCatalogue, catalogue))
        ? prior
        : null;
    final source = _source;
    Result<LoadedSnapshot, SyncFailure> result;
    if (current != null &&
        initial.lifecycle == WalletLifecycle.pendingWrite &&
        admitSyncFrame?.call(current.revision) == true) {
      // A sync does not invalidate the last complete snapshot. Avoid reopening
      // native storage, even when this reader has no cached native handle.
      result = Ok<LoadedSnapshot, SyncFailure>((
        snapshot: _stale(current),
        admitted: false,
      ));
    } else {
      result = bound != null && source is CatalogueSnapshotSource
          ? await source.loadFrom(key, current, bound)
          : await source.load(key, current);
    }
    if (!currentCatalogue()) return const Err(SyncClosedFailure());
    // The writer may have begun after the initial metadata read. Recheck its
    // intent and the full candidate stamp before using a busy fallback.
    if (result case Err(failure: SyncBusyFailure())
        when current != null &&
            admitSyncFrame?.call(current.revision) == true) {
      result = Ok<LoadedSnapshot, SyncFailure>((
        snapshot: _stale(current),
        admitted: false,
      ));
    }
    switch (result) {
      case Err(:final failure):
        _fail(key, slot, failure, invalidating: failure is! SyncBusyFailure);
        return Err(failure);
      case Ok(value: (:final snapshot, :final admitted)):
        // Exact only when the reader admitted this revision and it is still
        // the committed one once the load is over: a witness read before the
        // load would accept a cache the writer has since moved past.
        final settled = await _revisions.read(key);
        if (!currentCatalogue()) return const Err(SyncClosedFailure());
        // A write barrier, delete or re-import may have retired the snapshot
        // after this mapping started.
        if (slot.epoch != epoch) {
          return Err(slot.failure ?? const SyncNotFoundFailure());
        }
        final WalletRevisionState committed;
        switch (settled) {
          case Err(:final failure):
            if (failure is SyncNotFoundFailure) _fail(key, slot, failure);
            return Err(failure);
          case Ok(:final value)
              when value.lifecycle == WalletLifecycle.deleted ||
                  value.stamp.generation != snapshot.revision.generation:
            _fail(key, slot, const SyncNotFoundFailure());
            return const Err(SyncNotFoundFailure());
          case Ok(:final value):
            committed = value;
        }
        final reusedCurrent =
            current != null && identical(current.data, snapshot.data);
        // A source may return its stale cache for any writer intent. Only a
        // sync at this exact stamp may keep an already catalogue-valid snapshot;
        // repair, receive and every other pending write invalidate it.
        final pending = committed.lifecycle == WalletLifecycle.pendingWrite;
        if (pending &&
            !(reusedCurrent &&
                admitSyncFrame?.call(snapshot.revision) == true)) {
          _fail(key, slot, const SyncBusyFailure());
          return const Err(SyncBusyFailure());
        }
        final exact =
            admitted &&
            snapshot.revision.key == key &&
            snapshot.revision.generation == generation &&
            committed.lifecycle == WalletLifecycle.active &&
            committed.stamp == snapshot.revision;
        slot.snapshotCatalogue = exact
            ? catalogue
            : reusedCurrent
            ? slot.snapshotCatalogue
            : null;
        final published = pending ? _stale(snapshot) : snapshot;
        if (!identical(published, slot.snapshot)) {
          _publish(key, slot, published);
        }
        if (!admitted &&
            reusedCurrent &&
            published.stale &&
            committed.lifecycle == WalletLifecycle.active &&
            !committed.syncFailed &&
            committed.stamp == published.revision) {
          // The settled read can announce the resolution before the stale
          // publication. Queue a source reread under this load's own grant
          // without awaiting work that must run after this load.
          unawaited(_queueFrameRefresh(key, slot, catalogue));
        }
        if (snapshot.revision.generation != generation) {
          return const Err(SyncNotFoundFailure());
        }
        return Ok((snapshot: published, exact: exact));
    }
  }

  WalletSnapshot _stale(WalletSnapshot snapshot) =>
      snapshot.stale ? snapshot : WalletSnapshot(snapshot.data, stale: true);

  /// Loads, then returns the snapshot only if the reader admitted it and it was
  /// still the committed revision at the end of the load.
  Future<Result<WalletSnapshot, SyncFailure>> exact(
    WalletKey key,
    int generation,
  ) async => switch (await _enqueue(key, generation)) {
    // A busy writer can make the reader serve an older revision, or only its
    // cache: protocol decisions must not rely on either.
    Ok(value: (:final snapshot, exact: true)) => Ok(snapshot),
    Ok() => const Err(SyncBusyFailure()),
    Err(:final failure) => Err(failure),
  };

  void _publish(WalletKey key, _Slot slot, WalletSnapshot snapshot) {
    final generation = snapshot.revision.generation;
    if (slot.snapshot?.revision.generation != generation) {
      slot.derived.clear();
      slot.deriveFailures.clear();
    }
    slot.snapshot = snapshot;
    slot.failure = null;
    slot.notify();
    // Serve the addresses requested before this generation had a snapshot.
    slot.requested.removeWhere((request) => request.$1 < generation);
    for (final (requested, keychain, index) in slot.requested.toList()) {
      if (requested == generation) _derive(key, generation, keychain, index);
    }
  }

  void _fail(
    WalletKey key,
    _Slot slot,
    SyncFailure failure, {
    bool invalidating = true,
  }) {
    if (invalidating) slot.epoch++;
    slot.snapshot = null;
    slot.snapshotCatalogue = null;
    slot.failure = failure;
    slot.derived.clear();
    slot.deriveFailures.clear();
    slot.notify();
  }

  /// Retires blocked display after a local intent or an external metadata read.
  @internal
  bool discardBlockedFrame(WalletKey key) {
    final slot = _slots[key];
    if (_closed || slot == null) return false;
    final snapshot = slot.snapshot;
    if (snapshot != null &&
        blocksPublishedFrame?.call(snapshot.revision) == true) {
      _fail(key, slot, const SyncBusyFailure());
      return true;
    }
    return false;
  }

  void _changed(WalletRevisionState state) {
    final key = state.stamp.key;
    final slot = _slots[key];
    if (_closed || slot == null) return;
    if (state.lifecycle == WalletLifecycle.deleted) {
      _fail(key, slot, const SyncNotFoundFailure());
      return;
    }
    if (state.lifecycle == WalletLifecycle.pendingWrite) {
      discardBlockedFrame(key);
      return;
    }
    final snapshot = slot.snapshot;
    if (snapshot == null && slot.listeners.isEmpty) return;
    if (snapshot != null &&
        snapshot.revision == state.stamp &&
        snapshot.stale == state.syncFailed) {
      return;
    }
    unawaited(load(key, state.stamp.generation));
  }

  void _derive(WalletKey key, int generation, Keychain keychain, int index) {
    final slot = _slot(key);
    final id = (keychain, index);
    if (_closed ||
        slot.derived.containsKey(id) ||
        slot.deriving.contains(id) ||
        slot.snapshot?.revision.generation != generation) {
      return;
    }
    slot.deriving.add(id);
    unawaited(
      _trackRead(_source.derive(key, keychain, index)).then((result) {
        slot.deriving.remove(id);
        if (_closed || slot.snapshot?.revision.generation != generation) return;
        switch (result) {
          case Ok(:final value):
            slot.derived[id] = value;
          case Err(:final failure):
            slot.deriveFailures[id] = failure;
        }
        slot.notify();
      }),
    );
  }

  /// A projection of [key]'s snapshot for a handle of [generation].
  Observed<WalletValue<D>> observe<D extends Object>(
    WalletKey key,
    int generation,
    D? Function(WalletSnapshot) select, {
    SyncFailure absent = const SyncUnsupportedNetworkFailure(),
  }) => _Projection<D>(this, _slot(key), generation, (snapshot, slot) {
    final data = select(snapshot);
    return data == null ? Err(absent) : Ok(data);
  });

  /// [key]'s coins with the freezes applied. Unavailable, never unfrozen,
  /// while the freezes are not known. Listening requests freezes, not the wallet.
  Observed<WalletCoins> coins(WalletKey key, int generation, CoinView view) =>
      _Projection<CoinList>(this, _slot(key), generation, (snapshot, slot) {
        final freezeSnapshot = freezes.snapshot;
        if (freezeSnapshot == null) {
          final failure = freezes.failure;
          return failure == null ? null : Err(failure);
        }
        final partition = slot.partitionCoins(snapshot.data, freezeSnapshot);
        return Ok(switch (view) {
          CoinView.all => partition.all,
          CoinView.spendable => partition.spendable,
          CoinView.frozen => partition.frozen,
        });
      }, onDemand: freezes.demand);

  Observed<WalletAddressAt> addressAt(
    WalletKey key,
    int generation,
    int index,
    Keychain keychain,
  ) {
    void schedule() {
      // Remembered, so a request made before the first load is served once
      // a snapshot is published, without a hydration per subscriber.
      _slot(key).requested.add((generation, keychain, index));
      _derive(key, generation, keychain, index);
    }

    final projection = _Projection<DerivedAddress>(
      this,
      _slot(key),
      generation,
      (snapshot, slot) {
        final known =
            snapshot.addresses.at(index, keychain) ??
            slot.derived[(keychain, index)];
        if (known != null) return Ok(known);
        final failure = slot.deriveFailures[(keychain, index)];
        return failure == null ? null : Err(failure);
      },
      onDemand: schedule,
    );
    schedule();
    return projection;
  }

  Observed<WalletOwnership> owns(
    WalletKey key,
    int generation, {
    Uint8List? script,
    Outpoint? outpoint,
  }) => observe<Ownership>(key, generation, (snapshot) {
    final index = snapshot.ownership;
    if (index == null) return null;
    return Ownership(
      (script != null && index.ownsScript(script)) ||
          (outpoint != null && index.ownsOutpoint(outpoint)),
    );
  });

  WalletSnapshot? snapshotOf(WalletKey key) => _slots[key]?.snapshot;

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    try {
      await Future.wait([_subscription.cancel(), _freezeSubscription.cancel()]);
    } finally {
      for (final slot in _slots.values) {
        slot.closeAll();
      }
      await Future.wait([
        for (final slot in _slots.values) slot.tail,
        ..._pendingReads,
      ]);
    }
  }
}

enum CoinView { all, spendable, frozen }

typedef _CoinPartition = ({CoinList all, CoinList spendable, CoinList frozen});

final class _Slot {
  WalletSnapshot? snapshot;
  WalletCatalogueStamp? snapshotCatalogue;

  /// Advanced by every invalidation; a load publishes only if it is unchanged.
  int epoch = 0;
  SyncFailure? failure;
  Future<void> tail = Future.value();

  /// A snapshot refresh in flight for this wallet and its latest queued request.
  /// [refreshSettled] is the pending drain every waiter shares.
  bool refreshing = false;
  ({WalletCatalogueStamp? catalogue})? refreshRequest;
  Completer<void>? refreshSettled;
  final derived = <(Keychain, int), DerivedAddress>{};
  final deriveFailures = <(Keychain, int), SyncFailure>{};
  final deriving = <(Keychain, int)>{};

  /// Addresses requested by generation, derived once that generation has a
  /// published snapshot.
  final requested = <(int, Keychain, int)>{};
  final listeners = <_Listener>{};
  (WalletSnapshotData, PolicyRevision, _CoinPartition)? _coins;

  /// One partition for all views, independent of publication status.
  _CoinPartition partitionCoins(
    WalletSnapshotData data,
    FreezeSnapshot snapshot,
  ) {
    final memo = _coins;
    if (memo != null &&
        identical(memo.$1, data) &&
        memo.$2 == snapshot.revision) {
      return memo.$3;
    }
    final all = data.coinsWithFreezes(snapshot.outpoints);
    final spendable = <Coin>[];
    final frozen = <Coin>[];
    for (final coin in all) {
      (coin.frozen ? frozen : spendable).add(coin);
    }
    final partition = (
      all: all,
      spendable: CoinList(spendable),
      frozen: CoinList(frozen),
    );
    _coins = (data, snapshot.revision, partition);
    return partition;
  }

  void notify() {
    for (final listener in listeners.toList()) {
      listener.changed();
    }
  }

  void closeAll() {
    for (final listener in listeners.toList()) {
      listener.close();
    }
    listeners.clear();
  }
}

abstract interface class _Listener {
  void changed();
  void close();
}

/// Reads a slot's current snapshot. `now` is a pure projection; [onDemand] runs
/// when a value is requested and only schedules work, never inline.
final class _Projection<D extends Object> implements Observed<WalletValue<D>> {
  final WalletProjections _owner;
  final _Slot _slot;
  final int _generation;
  final Result<D, SyncFailure>? Function(WalletSnapshot, _Slot) _select;
  final void Function()? _onDemand;

  _Projection(
    this._owner,
    this._slot,
    this._generation,
    this._select, {
    this._onDemand,
  });

  @override
  WalletValue<D> get now {
    if (_owner.isClosed) return WalletValue<D>.closed();
    final snapshot = _slot.snapshot;
    if (snapshot == null) {
      final failure = _slot.failure;
      return failure == null
          ? WalletValue<D>.notLoaded()
          : WalletValue<D>.unavailable(failure);
    }
    if (snapshot.revision.generation != _generation) {
      // A handle never follows a delete or a re-import.
      return WalletValue<D>.unavailable(
        const SyncNotFoundFailure(),
        snapshot.revision,
      );
    }
    return switch (_select(snapshot, _slot)) {
      null => WalletValue<D>.notLoaded(),
      Err(:final failure) => WalletValue<D>.unavailable(
        failure,
        snapshot.revision,
      ),
      Ok(:final value) when snapshot.stale => WalletValue<D>.stale(
        value,
        snapshot.revision,
      ),
      Ok(:final value) => WalletValue<D>.ready(value, snapshot.revision),
    };
  }

  @override
  Stream<WalletValue<D>> get stream {
    late final StreamController<WalletValue<D>> controller;
    late final _Subscriber<D> subscriber;
    controller = StreamController<WalletValue<D>>(
      onListen: () {
        // Register before reading, so no publication falls in between.
        subscriber = _Subscriber<D>(this, controller);
        _slot.listeners.add(subscriber);
        subscriber.emit(now);
        if (_owner.isClosed) {
          subscriber.close();
        } else {
          _onDemand?.call();
        }
      },
      onCancel: () => _slot.listeners.remove(subscriber),
    );
    return controller.stream;
  }
}

final class _Subscriber<D extends Object> implements _Listener {
  final _Projection<D> _projection;
  final StreamController<WalletValue<D>> _controller;
  WalletValue<D>? _last;

  _Subscriber(this._projection, this._controller);

  void emit(WalletValue<D> value) {
    final last = _last;
    if (last != null && last.samePublication(value)) return;
    _last = value;
    _controller.add(value);
  }

  @override
  void changed() => emit(_projection.now);

  @override
  void close() {
    _projection._slot.listeners.remove(this);
    emit(WalletValue<D>.closed());
    unawaited(_controller.close());
  }
}
