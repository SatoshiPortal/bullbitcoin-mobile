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

/// Retains the descriptor witness from hydration through the final lease.
typedef SnapshotPublicationFence = Future<SnapshotLoadResult> Function(
  SnapshotLoadResult Function(WalletRevisionState) publish,
);

typedef FencedSnapshot = ({
  LoadedSnapshot loaded,
  SnapshotPublicationFence fence,
});

abstract interface class FencedSnapshotSource implements SnapshotSource {
  Future<Result<FencedSnapshot, SyncFailure>> loadFenced(
    WalletKey key,
    WalletSnapshot? current,
    WalletCatalogPort? catalogue,
  );
}

bool _sameCatalogue(WalletCatalogueStamp? a, WalletCatalogueStamp? b) =>
    a == null || b == null
    ? a == b
    : identical(a.grant, b.grant) && a.generation == b.generation;

typedef SnapshotLoadResult =
    Result<({WalletSnapshot snapshot, bool exact}), SyncFailure>;
typedef _LoadResult = SnapshotLoadResult;

final class _LoadRequest {
  final int generation;
  final WalletCatalogueStamp? catalogue;
  final settled = Completer<_LoadResult>();

  _LoadRequest(this.generation, this.catalogue);
}

/// The published values of every wallet in this isolate.
///
/// A slot holds one immutable snapshot. Publication builds the whole snapshot, then
/// assigns the slot's pointer once, then notifies: every `now` read without
/// an await in between sees the same snapshot.
///
/// After a commit elsewhere, the revision reader emits on [changes] when it
/// finds a new state, and `WalletNativeRuntime.refreshLocalState` re-reads it
/// after every worker outcome. A change for a wallet that has a snapshot or
/// subscribers schedules a reload here.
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
  StreamSubscription<void>? _catalogueSubscription;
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
    _catalogueSubscription = catalogueSignal?.changes.listen((_) {
      if (_closed) return;
      final catalogue = catalogueSignal?.capture();
      for (final entry in _slots.entries) {
        final slot = entry.value;
        if (_discardRevoked(slot)) continue;
        if (slot.snapshot != null &&
            !_sameCatalogue(slot.snapshotCatalogue, catalogue)) {
          unawaited(requestFrameRefresh(entry.key));
        }
      }
    });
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
    if (result case Ok(:final value)) {
      final slot = _slots[key];
      if (slot != null) _invalidateLifecycle(slot, value);
    }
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
  /// Concurrent calls and invalidations share one per-wallet drain.
  Future<Result<WalletRevision, SyncFailure>> load(
    WalletKey key,
    int generation, {
    WalletCatalogueStamp? catalogue,
  }) async => switch (await _enqueue(key, generation, catalogue: catalogue)) {
    Ok(:final value) => Ok(value.snapshot.revision),
    Err(:final failure) => Err(failure),
  };

  /// Invalidates a local read after a worker outcome or writer lease release,
  /// including a same-stamp resolution. The drain re-reads persisted state.
  @internal
  Future<void> requestFrameRefresh(WalletKey key) {
    if (_closed) return Future.value();
    final slot = _slots[key];
    if (slot == null ||
        (slot.snapshot == null &&
            slot.listeners.isEmpty &&
            slot.drain == null)) {
      return Future.value();
    }
    slot.refreshRequested = true;
    return _schedule(key, slot);
  }

  Future<void> _schedule(WalletKey key, _Slot slot) =>
      slot.drain ??= Future<void>.microtask(() => _drain(key, slot));

  Future<void> _drain(WalletKey key, _Slot slot) async {
    try {
      while (!_closed) {
        final refresh = slot.refreshRequested;
        final requests = slot.loads.toList();
        if (!refresh && requests.isEmpty) break;
        slot.refreshRequested = false;
        slot.loads.clear();
        try {
          await _rebuild(key, slot, requests, refresh: refresh);
        } on Object catch (error, stack) {
          // Programmer errors still reach explicit callers. An unexpected
          // failure in one pass cannot swallow requests queued during it.
          for (final request in requests) {
            if (!request.settled.isCompleted) {
              request.settled.completeError(error, stack);
            }
          }
          if (requests.isEmpty) Error.throwWithStackTrace(error, stack);
        }
      }
    } finally {
      slot.drain = null;
      if (_closed) {
        for (final request in slot.loads) {
          request.settled.complete(const Err(SyncClosedFailure()));
        }
        slot.loads.clear();
      } else if (slot.refreshRequested || slot.loads.isNotEmpty) {
        unawaited(_schedule(key, slot));
      }
    }
  }

  Future<_LoadResult> _enqueue(
    WalletKey key,
    int generation, {
    WalletCatalogueStamp? catalogue,
  }) {
    if (_closed) return Future.value(const Err(SyncClosedFailure()));
    final signal = catalogueSignal;
    final stamp = catalogue ?? signal?.capture();
    if (signal != null && (stamp == null || !signal.isCurrent(stamp))) {
      return Future.value(const Err(SyncClosedFailure()));
    }
    final slot = _slot(key);
    final request = _LoadRequest(generation, stamp);
    slot.loads.add(request);
    unawaited(_schedule(key, slot));
    return request.settled.future;
  }

  Future<void> _rebuild(
    WalletKey key,
    _Slot slot,
    List<_LoadRequest> requests, {
    required bool refresh,
  }) async {
    _discardRevoked(slot);
    final catalogue = catalogueSignal?.capture();
    final bound = catalogue == null ? null : bindCatalogue?.call(catalogue);
    final active = <_LoadRequest>[];
    for (final request in requests) {
      if ((catalogueSignal != null && bound == null) ||
          !_sameCatalogue(request.catalogue, catalogue)) {
        request.settled.complete(const Err(SyncClosedFailure()));
      } else {
        active.add(request);
      }
    }
    if ((catalogueSignal != null && bound == null) ||
        (!refresh && active.isEmpty)) {
      return;
    }

    void complete(_LoadResult result, {int? generation}) {
      for (final request in active) {
        if (request.settled.isCompleted) continue;
        request.settled.complete(
          generation == null || request.generation == generation
              ? result
              : const Err(SyncNotFoundFailure()),
        );
      }
    }

    bool currentCatalogue() {
      if (_closed) return false;
      if (catalogue == null || catalogueSignal?.isCurrent(catalogue) == true) {
        return true;
      }
      // The catalogue can change while a cold first load has neither a
      // snapshot nor listeners. Keep that invalidation, without letting work
      // captured under a revoked grant follow a new grant.
      if (identical(catalogueSignal?.capture()?.grant, catalogue.grant)) {
        slot.refreshRequested = true;
      }
      return false;
    }

    final state = await _revisions.read(key);
    if (!currentCatalogue()) {
      complete(const Err(SyncClosedFailure()));
      return;
    }
    if (state case Err(:final failure)) {
      if (failure is SyncNotFoundFailure) _invalidate(slot, failure);
      complete(Err(failure));
      return;
    }
    final initial = (state as Ok<WalletRevisionState, SyncFailure>).value;
    _invalidateLifecycle(slot, initial);
    final generation = initial.stamp.generation;
    if (initial.lifecycle == WalletLifecycle.deleted ||
        initial.stamp.key != key) {
      complete(const Err(SyncNotFoundFailure()));
      return;
    }
    final explicit = active.any((request) => request.generation == generation);
    if (!refresh && !explicit) {
      complete(const Err(SyncNotFoundFailure()));
      return;
    }
    final epoch = slot.epoch;
    final current = _sameCatalogue(slot.snapshotCatalogue, catalogue)
        ? slot.snapshot
        : null;
    final pending = initial.lifecycle == WalletLifecycle.pendingWrite;
    final heldBySync =
        current != null && admitSyncFrame?.call(current.revision) == true;
    if (pending && (heldBySync || !explicit)) {
      _markStale(slot);
      if (!explicit) return;
      // A same-stamp writer may resolve while this caller gets its old data.
      // Observe the resolution as an invalidation, not as a fresh publication.
      final settled = await _revisions.read(key);
      if (!currentCatalogue()) {
        complete(const Err(SyncClosedFailure()));
        return;
      }
      if (settled case Ok(:final value)) {
        _invalidateLifecycle(slot, value);
        if (value.lifecycle == WalletLifecycle.active) {
          slot.refreshRequested = true;
        }
      }
      final canKeep = switch (settled) {
        Ok(:final value)
            when value.lifecycle == WalletLifecycle.active &&
                value.stamp == current?.revision =>
          true,
        Ok(value: WalletRevisionState(lifecycle: WalletLifecycle.pendingWrite))
            when current != null =>
          admitSyncFrame?.call(current.revision) == true,
        _ => false,
      };
      complete(
        slot.epoch == epoch && canKeep && current != null
            ? Ok((snapshot: current, exact: false))
            : Err(slot.failure ?? const SyncBusyFailure()),
        generation: generation,
      );
      return;
    }
    if (!explicit &&
        current != null &&
        current.revision == initial.stamp &&
        !slot.heldStale &&
        current.stale == initial.syncFailed) {
      return;
    }

    final source = _source;
    SnapshotPublicationFence? fence;
    final Result<LoadedSnapshot, SyncFailure> loaded;
    if (source is FencedSnapshotSource) {
      switch (await source.loadFenced(key, current, bound)) {
        case Ok(:final value):
          loaded = Ok(value.loaded);
          fence = value.fence;
        case Err(:final failure):
          loaded = Err(failure);
      }
    } else {
      loaded = bound != null && source is CatalogueSnapshotSource
          ? await source.loadFrom(key, current, bound)
          : await source.load(key, current);
    }
    if (!currentCatalogue()) {
      complete(const Err(SyncClosedFailure()));
      return;
    }

    WalletRevisionState? witnessed;
    var changed = false;
    _LoadResult install(
      WalletRevisionState committed,
      WalletSnapshot candidate,
    ) {
      witnessed = committed;
      if (!currentCatalogue()) return const Err(SyncClosedFailure());
      if (slot.epoch != epoch || committed.stamp.generation != generation) {
        return Err(slot.failure ?? const SyncNotFoundFailure());
      }
      if (committed.lifecycle != WalletLifecycle.active ||
          committed.stamp != candidate.revision) {
        return const Err(SyncBusyFailure());
      }
      // No await from the final checks until the pointer is installed.
      final snapshot = candidate.stale == committed.syncFailed
          ? candidate
          : WalletSnapshot(candidate.data, stale: committed.syncFailed);
      slot.snapshotCatalogue = catalogue;
      changed = !identical(snapshot, slot.snapshot) || slot.heldStale;
      if (!identical(snapshot.data, slot.snapshot?.data)) slot._coins = null;
      slot.snapshot = snapshot;
      slot.heldStale = false;
      slot.failure = null;
      return Ok((snapshot: snapshot, exact: true));
    }

    final _LoadResult result;
    if (loaded case Ok(value: (snapshot: final candidate, admitted: true))
        when candidate.revision.key == key &&
            candidate.revision.generation == generation) {
      _LoadResult publish(WalletRevisionState state) =>
          install(state, candidate);
      result = fence != null
          ? await fence(publish)
          : switch (await _revisions.read(key)) {
              Ok(:final value) => publish(value),
              Err(:final failure) => Err(failure),
            };
    } else {
      result = switch (loaded) {
        Err(:final failure) => Err(failure),
        Ok() => const Err(SyncBusyFailure()),
      };
    }

    if (result is Ok) {
      final valid = currentCatalogue() && slot.epoch == epoch;
      if (valid && changed) _notifyPublished(key, slot, generation);
      complete(
        valid ? result : Err(slot.failure ?? const SyncClosedFailure()),
        generation: generation,
      );
      return;
    }
    // A refusal is not an invalidation. Recheck metadata to distinguish a
    // real lifecycle change from an unavailable lease or native store.
    final settled = witnessed == null ? await _revisions.read(key) : null;
    if (!currentCatalogue()) {
      complete(const Err(SyncClosedFailure()));
      return;
    }
    final committed =
        witnessed ??
        switch (settled) {
          Ok(:final value) => value,
          _ => null,
        };
    if (committed != null) {
      _invalidateLifecycle(slot, committed);
      if (committed.lifecycle == WalletLifecycle.pendingWrite) {
        _markStale(slot);
      } else if (committed.lifecycle == WalletLifecycle.active &&
          committed.stamp != initial.stamp) {
        slot.refreshRequested = true;
      }
    }
    if (slot.epoch != epoch) {
      complete(Err(slot.failure ?? const SyncNotFoundFailure()));
      return;
    }
    if (result case Err(:final failure)) {
      if (failure is SyncBusyFailure &&
          current != null &&
          admitSyncFrame?.call(current.revision) == true) {
        complete(Ok((snapshot: current, exact: false)), generation: generation);
        return;
      }
      if (slot.snapshot == null && explicit) {
        slot.failure = failure;
        slot.notify();
      }
    }
    complete(result, generation: generation);
  }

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

  void _notifyPublished(WalletKey key, _Slot slot, int generation) {
    slot.notify();
    // Serve the addresses requested before this generation had a snapshot.
    slot.requested.removeWhere((request) => request.$1 < generation);
    for (final (requested, keychain, index) in slot.requested.toList()) {
      if (requested == generation) _derive(key, generation, keychain, index);
    }
  }

  void _invalidate(_Slot slot, SyncFailure failure) {
    slot.epoch++;
    slot.snapshot = null;
    slot.snapshotCatalogue = null;
    slot.heldStale = false;
    slot.failure = failure;
    slot.derived.clear();
    slot.deriveFailures.clear();
    slot._coins = null;
    slot.notify();
  }

  void _invalidateLifecycle(_Slot slot, WalletRevisionState state) {
    final previous = slot.snapshot?.revision;
    final stamp = state.stamp;
    if (previous != null &&
        (stamp.generation > previous.generation ||
            (state.lifecycle == WalletLifecycle.deleted &&
                stamp.generation == previous.generation &&
                stamp.revision >= previous.revision))) {
      _invalidate(slot, const SyncNotFoundFailure());
    } else if (previous == null &&
        state.lifecycle == WalletLifecycle.deleted &&
        slot.failure is! SyncNotFoundFailure) {
      _invalidate(slot, const SyncNotFoundFailure());
    }
  }

  bool _grantIsCurrent(_Slot slot) =>
      catalogueSignal == null ||
      identical(
        catalogueSignal?.capture()?.grant,
        slot.snapshotCatalogue?.grant,
      );

  bool _discardRevoked(_Slot slot) {
    if (slot.snapshot == null || _grantIsCurrent(slot)) return false;
    _invalidate(slot, const SyncClosedFailure());
    return true;
  }

  void _markStale(_Slot slot) {
    if (slot.snapshot == null || slot.heldStale) return;
    slot.heldStale = true;
    slot.notify();
  }

  /// Preserves the snapshot, even when a local writer reserves a different
  /// intent. Legacy projections can reflect the barrier as stale.
  @internal
  void markPendingWrite(WalletRevisionState state) {
    final slot = _slots[state.stamp.key];
    if (_closed || slot == null) return;
    _invalidateLifecycle(slot, state);
    final snapshot = slot.snapshot;
    if (snapshot != null &&
        state.lifecycle == WalletLifecycle.pendingWrite &&
        blocksPublishedFrame?.call(snapshot.revision) == true) {
      _markStale(slot);
    }
  }

  void _changed(WalletRevisionState state) {
    final key = state.stamp.key;
    final slot = _slots[key];
    if (_closed || slot == null) return;
    // Lifecycle advances can retire an older generation immediately. A
    // notification never installs data or authorizes a rebuild at its stamp.
    final interested = slot.snapshot != null;
    _invalidateLifecycle(slot, state);
    if (interested || slot.listeners.isNotEmpty || slot.drain != null) {
      slot.refreshRequested = true;
      unawaited(_schedule(key, slot));
    }
  }

  void _derive(WalletKey key, int generation, Keychain keychain, int index) {
    final slot = _slot(key);
    final id = (keychain, index);
    final epoch = slot.epoch;
    if (_closed ||
        !_grantIsCurrent(slot) ||
        slot.derived.containsKey(id) ||
        slot.deriving.contains(id) ||
        slot.snapshot?.revision.generation != generation) {
      return;
    }
    slot.deriving.add(id);
    unawaited(
      _trackRead(_source.derive(key, keychain, index)).then((result) {
        slot.deriving.remove(id);
        if (_closed || !_grantIsCurrent(slot)) return;
        final current = slot.snapshot;
        if (current == null) return;
        final currentGeneration = current.revision.generation;
        if (slot.epoch != epoch || currentGeneration != generation) {
          // The current publication may have requested this address while
          // the old derivation still held its deduplication entry.
          if (slot.requested.contains((currentGeneration, keychain, index)) &&
              current.addresses.at(index, keychain) == null) {
            _derive(key, currentGeneration, keychain, index);
          }
          return;
        }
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

  WalletSnapshot? snapshotOf(WalletKey key) {
    final slot = _slots[key];
    return !_closed && slot != null && _grantIsCurrent(slot)
        ? slot.snapshot
        : null;
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    try {
      await Future.wait([
        _subscription.cancel(),
        _freezeSubscription.cancel(),
        if (_catalogueSubscription case final subscription?)
          subscription.cancel(),
      ]);
    } finally {
      for (final slot in _slots.values) {
        _invalidate(slot, const SyncClosedFailure());
        slot.closeAll();
      }
      await Future.wait([
        for (final slot in _slots.values) ?slot.drain,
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
  bool heldStale = false;
  Future<void>? drain;
  bool refreshRequested = false;
  final loads = <_LoadRequest>[];
  final derived = <(Keychain, int), DerivedAddress>{};
  final deriveFailures = <(Keychain, int), SyncFailure>{};
  final deriving = <(Keychain, int)>{};

  /// Addresses requested by generation, derived once that generation has a
  /// published snapshot.
  final requested = <(int, Keychain, int)>{};
  final listeners = <_Listener>{};

  /// Compatibility seam: policy-only changes reuse these native facts. Move
  /// the complete partition into the public snapshot with its policy revision.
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
    if (!_owner._grantIsCurrent(_slot)) {
      return WalletValue<D>.unavailable(const SyncClosedFailure());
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
      Ok(:final value) when snapshot.stale || _slot.heldStale =>
        WalletValue<D>.stale(value, snapshot.revision),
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
