import 'dart:async';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart'
    show WalletCatalogueSignal, WalletCatalogueStamp;

import '../domain/observed.dart';
import '../domain/ports/wallet_revision_reader_port.dart';
import '../domain/ports/wallet_catalog_port.dart';
import '../domain/sync_failure.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import '../domain/wallet_snapshot.dart';
import '../domain/wallet_values.dart';
import 'freeze_authority.dart';

/// Everything one revision of a wallet publishes, mapped once from the native
/// handle and reused for every status that revision is later published with.
/// Never exported: consumers see projections of it.
final class WalletSnapshotData {
  final WalletRevision revision;
  final Balances balances;
  final List<NativeUtxo> utxos;
  final ChainTransactionList transactions;
  final AddressBook addresses;

  /// The durable BDK freezes at this revision, independently of Labels.
  final Set<Outpoint> nativeFreezeLocks;

  /// Null for Liquid, whose index LWK does not expose.
  final OwnershipIndex? ownership;

  WalletSnapshotData({
    required this.revision,
    required this.balances,
    required CoinList coins,
    required this.transactions,
    required this.addresses,
    required this.ownership,
    this.nativeFreezeLocks = const {},
  }) : utxos = List.unmodifiable(coins.map(NativeUtxo.fromCoin));

  Iterable<Coin> classifyCoins(Set<Outpoint> labelled) => utxos.map(
    (utxo) => utxo.classify(
      frozen:
          nativeFreezeLocks.contains(utxo.outpoint) ||
          labelled.contains(utxo.outpoint),
    ),
  );

  CoinList coinsWithFreezes(Set<Outpoint> labelled) =>
      CoinList(classifyCoins(labelled).toList());
}

/// One publication: the mapped [data] of a revision and its status. A status
/// change at the same revision keeps the same data.
final class MappedWalletSnapshot {
  final WalletSnapshotData data;
  final bool stale;

  const MappedWalletSnapshot(this.data, {required this.stale});

  WalletRevision get revision => data.revision;
  Balances get balances => data.balances;
  ChainTransactionList get transactions => data.transactions;
  AddressBook get addresses => data.addresses;
  OwnershipIndex? get ownership => data.ownership;
}

/// A loaded snapshot and whether the reader admitted it as the committed
/// revision. A cache served while the writer held the wallet is not admitted.
typedef LoadedSnapshot = ({MappedWalletSnapshot snapshot, bool admitted});

/// Hydrates and maps a wallet without network access. Implementations reuse
/// [current]'s data when its revision is unchanged, so a revision is mapped
/// at most once; they return [current] itself when its staleness is
/// unchanged too.
abstract interface class SnapshotSource {
  Future<Result<LoadedSnapshot, SyncFailure>> load(
    WalletKey key,
    MappedWalletSnapshot? current,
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
    MappedWalletSnapshot? current,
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
  /// Observes the already-held local lease, if any. Delivery is asynchronous.
  /// Returns a cancellation callback, or null if there is no local holder.
  void Function()? watchLeaseRelease(WalletKey key, void Function() wake);

  /// [beforeAdmission] runs synchronously just before the hydration lease, not before asynchronous preparation.
  Future<Result<FencedSnapshot, SyncFailure>> loadFenced(
    WalletKey key,
    MappedWalletSnapshot? current,
    WalletCatalogPort? catalogue, {
    void Function()? beforeAdmission,
  });
}

bool _sameCatalogue(WalletCatalogueStamp? a, WalletCatalogueStamp? b) =>
    a == null || b == null
    ? a == b
    : identical(a.grant, b.grant) && a.generation == b.generation;

typedef SnapshotLoadResult =
    Result<({MappedWalletSnapshot snapshot, bool exact}), SyncFailure>;
typedef _LoadResult = SnapshotLoadResult;

typedef _Policy = ({FreezeSnapshot? snapshot, SyncFailure? failure});

bool _samePolicy(_Policy a, _Policy b) =>
    identical(a.snapshot, b.snapshot) &&
    a.failure.runtimeType == b.failure.runtimeType;

/// The only installed pointer. The public value and legacy projections share
/// its facts and partition; the remaining fields are not consumer evidence.
final class _Publication {
  final MappedWalletSnapshot native;
  final WalletSnapshot value;
  final WalletCatalogueStamp? catalogue;
  final _Policy policy;
  final SnapshotPublicationFence? fence;

  const _Publication(
    this.native,
    this.value,
    this.catalogue,
    this.policy,
    this.fence,
  );

  static WalletSnapshot view(
    WalletSnapshotData facts,
    _Policy policy,
    _Publication? previous,
  ) {
    final sameFacts =
        previous != null && identical(previous.native.data, facts);
    final partition = switch (policy.snapshot) {
      null => null,
      final known
          when sameFacts && identical(previous.policy.snapshot, known) =>
        previous.value.coins,
      final known => CoinPartition.classify(
        facts.classifyCoins(known.outpoints),
      ),
    };
    if (sameFacts && identical(previous.value.coins, partition)) {
      return previous.value;
    }
    return WalletSnapshot(
      balances: facts.balances,
      history: facts.transactions,
      addresses: facts.addresses,
      utxos: facts.utxos,
      coins: partition,
      ownership: facts.ownership,
    );
  }
}

final class _LoadRequest {
  final int generation;
  final WalletCatalogueStamp? catalogue;
  final bool restores;
  final settled = Completer<_LoadResult>();

  _LoadRequest(this.generation, this.catalogue, {required this.restores});
}

/// A pending refresh and the catalogue under which it was accepted.
/// A null catalogue represents the unbound scope, not a missing request.
final class _FrameRefresh {
  final WalletCatalogueStamp? catalogue;

  const _FrameRefresh(this.catalogue);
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
        slot.discardColdPublicationOutside(catalogue);
        final wake = slot.publicationWake;
        if (wake != null && !_sameCatalogue(wake.catalogue, catalogue)) {
          slot.cancelPublicationWake();
        }
        if (_discardRevoked(slot)) continue;
        if (slot.snapshot != null &&
            !_sameCatalogue(slot.snapshotCatalogue, catalogue)) {
          slot.cancelPublicationWake();
          unawaited(requestFrameRefresh(entry.key));
        }
      }
    });
    _freezeSubscription = freezes.changes.listen((_) {
      if (_closed) return;
      for (final entry in _slots.entries.toList()) {
        if (entry.value.publication == null) continue;
        unawaited(requestFrameRefresh(entry.key));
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
  }) async => switch (await _enqueue(
    key,
    generation,
    catalogue: catalogue,
    restores: true,
  )) {
    Ok(:final value) => Ok(value.snapshot.revision),
    Err(:final failure) => Err(failure),
  };

  /// Invalidates a local read after a worker outcome or writer lease release,
  /// including a same-stamp resolution. The drain re-reads persisted state.
  @internal
  Future<void> requestFrameRefresh(WalletKey key) {
    if (_closed) return Future.value();
    final slot = _slots[key];
    if (slot == null) return Future.value();
    final catalogue = catalogueSignal?.capture();
    if (slot.coldPublication case final demand?) {
      if (_sameCatalogue(demand.catalogue, catalogue)) {
        demand.ready = true;
        return _schedule(key, slot);
      }
      slot.coldPublication = null;
    }
    if (!_rememberRefresh(
      slot,
      catalogue,
      independent: slot.snapshot != null || slot.listeners.isNotEmpty,
    )) {
      return Future.value();
    }
    return _schedule(key, slot);
  }

  bool _rememberRefresh(
    _Slot slot,
    WalletCatalogueStamp? catalogue, {
    required bool independent,
  }) {
    // Without independent interest, only work admitted to this catalogue can authorize another pass.
    if (!independent) {
      if (slot.drain == null) return false;
      final scope = slot.drainScope;
      final sameScope =
          scope != null && _sameCatalogue(scope.catalogue, catalogue);
      if (!sameScope &&
          !slot.loads.any(
            (request) => _sameCatalogue(request.catalogue, catalogue),
          )) {
        return false;
      }
    }
    slot.pendingRefresh = _FrameRefresh(catalogue);
    return true;
  }

  _Policy _policy() => (snapshot: freezes.snapshot, failure: freezes.failure);

  Future<void> _schedule(WalletKey key, _Slot slot) {
    // Withdrawal is an invalidation, not admission of new facts or a new
    // classification. Do it at the drain's ingress even if mapping is held
    // or the writer owns the lease. An in-flight candidate cannot undo it.
    final policy = _policy();
    final previous = slot.publication;
    if (policy.snapshot == null &&
        previous != null &&
        _grantIsCurrent(slot) &&
        !_samePolicy(previous.policy, policy)) {
      slot.publication = _Publication(
        previous.native,
        _Publication.view(previous.native.data, policy, previous),
        previous.catalogue,
        policy,
        previous.fence,
      );
      if (slot.publicationWake?.ready != true) slot.cancelPublicationWake();
      slot.notify();
    }
    return slot.drain ??= Future<void>.microtask(() => _drain(key, slot));
  }

  /// Waits for an already requested publication, without scheduling a load.
  Future<void> settlePublication(WalletKey key) =>
      _slots[key]?.drain ?? Future.value();

  Future<void> _drain(WalletKey key, _Slot slot) async {
    try {
      while (!_closed) {
        final refresh = slot.pendingRefresh;
        final requests = slot.loads.toList();
        final wake = slot.publicationWake;
        final resume = wake?.ready == true ? wake : null;
        final cold = slot.coldPublication;
        final restore = cold?.ready == true ? cold : null;
        if (refresh == null &&
            requests.isEmpty &&
            resume == null &&
            restore == null) {
          break;
        }
        if (resume != null) slot.cancelPublicationWake();
        if (restore != null) restore.ready = false;
        slot.pendingRefresh = null;
        slot.loads.clear();
        try {
          await _rebuild(
            key,
            slot,
            requests,
            refreshRequest: refresh,
            wake: resume,
            restore: restore,
          );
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
      slot.drainScope = null;
      if (_closed) {
        for (final request in slot.loads) {
          request.settled.complete(const Err(SyncClosedFailure()));
        }
        slot.loads.clear();
      } else if (slot.pendingRefresh != null ||
          slot.loads.isNotEmpty ||
          slot.publicationWake?.ready == true ||
          slot.coldPublication?.ready == true) {
        unawaited(_schedule(key, slot));
      }
    }
  }

  Future<_LoadResult> _enqueue(
    WalletKey key,
    int generation, {
    WalletCatalogueStamp? catalogue,
    bool restores = false,
  }) {
    if (_closed) return Future.value(const Err(SyncClosedFailure()));
    final signal = catalogueSignal;
    final stamp = catalogue ?? signal?.capture();
    if (signal != null && (stamp == null || !signal.isCurrent(stamp))) {
      return Future.value(const Err(SyncClosedFailure()));
    }
    final slot = _slot(key);
    final request = _LoadRequest(generation, stamp, restores: restores);
    slot.loads.add(request);
    unawaited(_schedule(key, slot));
    return request.settled.future;
  }

  Future<void> _rebuild(
    WalletKey key,
    _Slot slot,
    List<_LoadRequest> requests, {
    required _FrameRefresh? refreshRequest,
    required _PublicationWake? wake,
    required _ColdPublication? restore,
  }) async {
    _discardRevoked(slot);
    final catalogue = catalogueSignal?.capture();
    // A later listener or grant does not authorize a signal received under a different catalogue.
    final refresh =
        refreshRequest != null &&
        _sameCatalogue(refreshRequest.catalogue, catalogue);
    slot.discardColdPublicationOutside(catalogue);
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
    final pendingWake =
        wake != null && _sameCatalogue(wake.catalogue, catalogue) ? wake : null;
    final pendingRestore = identical(restore, slot.coldPublication)
        ? restore
        : null;
    if (catalogueSignal != null && bound == null) {
      slot.coldPublication = null;
      return;
    }
    if (!refresh &&
        active.isEmpty &&
        pendingWake == null &&
        pendingRestore == null) {
      return;
    }
    slot.drainScope = _FrameRefresh(catalogue);

    void rememberColdPublication([int? generation]) {
      if (slot.snapshot != null) return;
      // Capture demand before reading: a writer can release before the failed attempt delivers Busy.
      // The record does not schedule anything until an independent release or refresh arrives.
      for (final request in active) {
        if (!request.restores ||
            (generation != null && generation != request.generation)) {
          continue;
        }
        final pending = slot.coldPublication;
        if (pending == null || pending.generation < request.generation) {
          slot.coldPublication = _ColdPublication(
            request.catalogue,
            request.generation,
          );
        }
      }
    }

    rememberColdPublication();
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
      final latest = catalogueSignal?.capture();
      slot.discardColdPublicationOutside(latest);
      if (pendingRestore == null && identical(latest?.grant, catalogue.grant)) {
        slot.pendingRefresh = _FrameRefresh(latest);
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
      if (failure is! SyncBusyFailure) slot.coldPublication = null;
      complete(Err(failure));
      return;
    }
    final initial = (state as Ok<WalletRevisionState, SyncFailure>).value;
    _invalidateLifecycle(slot, initial);
    final generation = initial.stamp.generation;
    if (initial.lifecycle == WalletLifecycle.deleted ||
        initial.stamp.key != key) {
      slot.coldPublication = null;
      complete(const Err(SyncNotFoundFailure()));
      return;
    }
    final explicit = active.any((request) => request.generation == generation);
    if (slot.coldPublication case final cold?
        when cold.generation != generation) {
      slot.coldPublication = null;
    }
    if (explicit) rememberColdPublication(generation);
    final resumed =
        pendingWake?.generation == generation ||
        (pendingRestore?.generation == generation &&
            identical(slot.coldPublication, pendingRestore));
    if (!refresh && !explicit && !resumed) {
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
          slot.pendingRefresh = _FrameRefresh(catalogue);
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
    final previous = slot.publication;
    bool nativeMatches(
      _Publication published,
      WalletRevision stamp,
      bool stale,
    ) =>
        _sameCatalogue(published.catalogue, catalogue) &&
        published.native.revision == stamp &&
        !slot.heldStale &&
        published.native.stale == stale;

    final coldDemand =
        explicit ||
        resumed ||
        (refresh &&
            slot.listeners.any(
              (listener) => listener.generation == generation,
            ));

    // A first publication or an update can be due independently of the result owed to explicit callers.
    bool publicationPending(WalletRevision stamp, bool stale) {
      if (_closed ||
          slot.epoch != epoch ||
          !_sameCatalogue(catalogueSignal?.capture(), catalogue)) {
        return false;
      }
      final published = slot.publication;
      return published == null
          ? coldDemand
          : !nativeMatches(published, stamp, stale) ||
                !_samePolicy(published.policy, _policy());
    }

    final policyOnly =
        !explicit &&
        previous != null &&
        nativeMatches(previous, initial.stamp, initial.syncFailed);

    final source = _source;
    SnapshotPublicationFence? fence;
    final Result<LoadedSnapshot, SyncFailure> loaded;
    if (policyOnly) {
      // Further policy changes coalesce behind the same holder. Its release
      // retries against the latest policy, not the one that was refused.
      if (slot.publicationWake != null ||
          !publicationPending(initial.stamp, initial.syncFailed)) {
        return;
      }
      loaded = Ok((snapshot: previous.native, admitted: true));
      fence = previous.fence;
    } else if (source is FencedSnapshotSource) {
      final mapped = await _watchPublicationAdmission(
        key,
        slot,
        source,
        catalogue,
        generation,
        () => publicationPending(initial.stamp, initial.syncFailed),
        (arm) => source.loadFenced(key, current, bound, beforeAdmission: arm),
      );
      switch (mapped) {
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
    var retryPolicy = false;
    _LoadResult install(
      WalletRevisionState committed,
      MappedWalletSnapshot candidate,
      WalletSnapshot value,
      _Policy policy,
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
      if (!_samePolicy(policy, _policy())) {
        retryPolicy = true;
        return const Err(SyncBusyFailure());
      }
      // No await from the final checks until the pointer is installed.
      final snapshot = candidate.stale == committed.syncFailed
          ? candidate
          : MappedWalletSnapshot(candidate.data, stale: committed.syncFailed);
      changed =
          !identical(snapshot, slot.snapshot) ||
          !identical(value, slot.publication?.value) ||
          !_samePolicy(slot.publication?.policy ?? policy, policy) ||
          slot.heldStale;
      slot.cancelPublicationWake();
      slot.coldPublication = null;
      slot.publication = _Publication(
        snapshot,
        value,
        catalogue,
        policy,
        fence,
      );
      slot.heldStale = false;
      slot.failure = null;
      return Ok((snapshot: snapshot, exact: true));
    }

    _LoadResult result;
    if (loaded case Ok(value: (snapshot: final candidate, admitted: true))
        when candidate.revision.key == key &&
            candidate.revision.generation == generation) {
      do {
        retryPolicy = false;
        final policy = _policy();
        final value = _Publication.view(
          candidate.data,
          policy,
          slot.publication,
        );
        _LoadResult publish(WalletRevisionState state) =>
            install(state, candidate, value, policy);
        final activeFence = fence;
        if (activeFence == null) {
          result = switch (await _revisions.read(key)) {
            Ok(:final value) => publish(value),
            Err(:final failure) => Err(failure),
          };
        } else if (source is FencedSnapshotSource) {
          result = await _watchPublicationAdmission(
            key,
            slot,
            source,
            catalogue,
            generation,
            // Hydration can observe a newer stamp than the first metadata read.
            () => publicationPending(candidate.revision, candidate.stale),
            (arm) {
              arm();
              return activeFence(publish);
            },
          );
        } else {
          result = await activeFence(publish);
        }
        // A policy-only conflict can rebuild the view without reopening or
        // remapping the already prepared native facts.
      } while (retryPolicy && currentCatalogue() && slot.epoch == epoch);
    } else {
      result = switch (loaded) {
        Err(:final failure) => Err(failure),
        Ok() => const Err(SyncBusyFailure()),
      };
    }

    if (result is Ok) {
      final valid = currentCatalogue() && slot.epoch == epoch;
      if (valid && changed) {
        if (policyOnly) {
          slot.notify();
        } else {
          _notifyPublished(key, slot, generation);
        }
      }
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
    final missing = switch (settled) {
      Err(failure: SyncNotFoundFailure()) => true,
      _ => false,
    };
    if (missing) {
      slot.cancelPublicationWake();
      slot.coldPublication = null;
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
        slot.pendingRefresh = _FrameRefresh(catalogue);
      }
    }
    if (slot.epoch != epoch) {
      complete(Err(slot.failure ?? const SyncNotFoundFailure()));
      return;
    }
    if (result case Err(:final failure)) {
      if (failure is SyncNotFoundFailure) slot.cancelPublicationWake();
      if (failure is! SyncBusyFailure) slot.coldPublication = null;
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

  Future<Result<T, SyncFailure>> _watchPublicationAdmission<T>(
    WalletKey key,
    _Slot slot,
    FencedSnapshotSource source,
    WalletCatalogueStamp? catalogue,
    int generation,
    bool Function() publicationPending,
    Future<Result<T, SyncFailure>> Function(void Function() arm) attempt,
  ) async {
    var released = false;
    var busy = false;
    _PublicationWake? waiting;
    void wake() {
      released = true;
      final entry = waiting;
      if (!busy || entry == null || !identical(slot.publicationWake, entry)) {
        return;
      }
      if (_closed || !_sameCatalogue(catalogueSignal?.capture(), catalogue)) {
        slot.cancelPublicationWake();
        return;
      }
      // Carry the original fences into the drain rather than minting a new explicit request or following a later grant.
      entry.ready = true;
      unawaited(_schedule(key, slot));
    }

    // Arm at the actual admission, after any async preparation.
    // If release beats delivery of Busy, latch it until the attempt reports its result.
    void arm() {
      if (slot.publicationWake != null || !publicationPending()) return;
      final cancel = source.watchLeaseRelease(key, wake);
      if (cancel == null) return;
      waiting = _PublicationWake(catalogue, generation, cancel);
      slot.publicationWake = waiting;
    }

    try {
      final result = await attempt(arm);
      if (result case Err(failure: SyncBusyFailure())) {
        busy = true;
        if (released) wake();
      }
      return result;
    } finally {
      if (!busy &&
          waiting != null &&
          identical(slot.publicationWake, waiting)) {
        slot.cancelPublicationWake();
      }
    }
  }

  /// Loads, then returns the snapshot only if the reader admitted it and it was
  /// still the committed revision at the end of the load.
  Future<Result<MappedWalletSnapshot, SyncFailure>> exact(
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
    slot.cancelPublicationWake();
    slot.coldPublication = null;
    slot.epoch++;
    slot.publication = null;
    slot.heldStale = false;
    slot.failure = failure;
    slot.derived.clear();
    slot.deriveFailures.clear();
    slot.notify();
  }

  void _invalidateLifecycle(_Slot slot, WalletRevisionState state) {
    final previous = slot.snapshot?.revision;
    final stamp = state.stamp;
    final cold = slot.coldPublication;
    if (cold != null &&
        (state.lifecycle == WalletLifecycle.deleted ||
            stamp.generation > cold.generation)) {
      slot.coldPublication = null;
    }
    final generation = previous?.generation ?? slot.publicationWake?.generation;
    if ((generation != null && stamp.generation > generation) ||
        (previous != null &&
            state.lifecycle == WalletLifecycle.deleted &&
            stamp.generation == previous.generation &&
            stamp.revision >= previous.revision)) {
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
    final catalogue = catalogueSignal?.capture();
    // Lifecycle advances can retire an older generation immediately. A
    // notification never installs data or authorizes a rebuild at its stamp.
    final interested = slot.snapshot != null;
    _invalidateLifecycle(slot, state);
    if (_rememberRefresh(
      slot,
      catalogue,
      independent: interested || slot.listeners.isNotEmpty,
    )) {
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

  /// Explicit local derivation; it does not register demand or publish data.
  Future<Result<DerivedAddress, SyncFailure>> deriveAddress(
    WalletKey key,
    int generation,
    Keychain keychain,
    int index,
  ) async {
    if (_closed) return const Err(SyncClosedFailure());
    if (index < 0) return const Err(SyncInvalidAddressFailure());
    final slot = _slots[key];
    if (slot == null || published(key, generation) == null) {
      return const Err(SyncNotFoundFailure());
    }
    final epoch = slot.epoch;
    final catalogue = catalogueSignal?.capture();
    final result = await _trackRead(_source.derive(key, keychain, index));
    final current = await this.generation(key);
    if (_closed ||
        (catalogue != null &&
            !identical(catalogue.grant, catalogueSignal?.capture()?.grant))) {
      return const Err(SyncClosedFailure());
    }
    return switch (current) {
      Err(:final failure) => Err(failure),
      Ok(:final value)
          when value == generation &&
              slot.epoch == epoch &&
              published(key, generation) != null =>
        result,
      Ok() => const Err(SyncNotFoundFailure()),
    };
  }

  /// A projection of [key]'s snapshot for a handle of [generation].
  Observed<WalletValue<D>> observe<D extends Object>(
    WalletKey key,
    int generation,
    D? Function(MappedWalletSnapshot) select, {
    SyncFailure absent = const SyncUnsupportedNetworkFailure(),
  }) => _Projection<D>(this, _slot(key), generation, (snapshot, slot) {
    final data = select(snapshot);
    return data == null ? Err(absent) : Ok(data);
  });

  /// [key]'s coins with the freezes applied. Unavailable, never unfrozen,
  /// while the freezes are not known. Listening requests freezes, not the wallet.
  Observed<WalletCoins> coins(WalletKey key, int generation, CoinView view) =>
      _Projection<CoinList>(this, _slot(key), generation, (snapshot, slot) {
        final publication = slot.publication;
        final partition = publication?.value.coins;
        if (partition == null) {
          final failure = publication?.policy.failure;
          return failure == null ? null : Err(failure);
        }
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

  MappedWalletSnapshot? snapshotOf(WalletKey key) {
    final slot = _slots[key];
    return !_closed && slot != null && _grantIsCurrent(slot)
        ? slot.snapshot
        : null;
  }

  WalletSnapshot? published(WalletKey key, int generation) {
    final slot = _slots[key];
    final publication = slot?.publication;
    return !_closed &&
            slot != null &&
            publication?.native.revision.generation == generation &&
            _grantIsCurrent(slot)
        ? publication?.value
        : null;
  }

  Stream<WalletSnapshot?> snapshots(WalletKey key, int generation) {
    late final StreamController<WalletSnapshot?> controller;
    late final _SnapshotSubscriber subscriber;
    controller = StreamController<WalletSnapshot?>(
      onListen: () {
        final slot = _slot(key);
        subscriber = _SnapshotSubscriber(
          controller,
          () => published(key, generation),
          slot,
          generation,
        );
        slot.listeners.add(subscriber);
        subscriber.changed();
        if (_closed) subscriber.close();
      },
      onCancel: () => subscriber.slot.listeners.remove(subscriber),
    );
    return controller.stream;
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    for (final slot in _slots.values) {
      slot.cancelPublicationWake();
      slot.coldPublication = null;
    }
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

final class _ColdPublication {
  final WalletCatalogueStamp? catalogue;
  final int generation;
  bool ready = false;

  _ColdPublication(this.catalogue, this.generation);
}

final class _PublicationWake {
  final WalletCatalogueStamp? catalogue;
  final int generation;
  final void Function() cancel;
  bool ready = false;

  _PublicationWake(this.catalogue, this.generation, this.cancel);
}

final class _Slot {
  _Publication? publication;

  MappedWalletSnapshot? get snapshot => publication?.native;
  WalletCatalogueStamp? get snapshotCatalogue => publication?.catalogue;

  /// Advanced by every invalidation; a load publishes only if it is unchanged.
  int epoch = 0;
  SyncFailure? failure;
  bool heldStale = false;
  Future<void>? drain;
  _FrameRefresh? drainScope;
  _FrameRefresh? pendingRefresh;
  _PublicationWake? publicationWake;
  _ColdPublication? coldPublication;
  final loads = <_LoadRequest>[];
  final derived = <(Keychain, int), DerivedAddress>{};
  final deriveFailures = <(Keychain, int), SyncFailure>{};
  final deriving = <(Keychain, int)>{};

  /// Addresses requested by generation, derived once that generation has a
  /// published snapshot.
  final requested = <(int, Keychain, int)>{};
  final listeners = <_Listener>{};

  void cancelPublicationWake() {
    publicationWake?.cancel();
    publicationWake = null;
  }

  void discardColdPublicationOutside(WalletCatalogueStamp? catalogue) {
    final pending = coldPublication;
    if (pending != null && !_sameCatalogue(pending.catalogue, catalogue)) {
      coldPublication = null;
    }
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
  int get generation;
  void changed();
  void close();
}

final class _SnapshotSubscriber implements _Listener {
  final StreamController<WalletSnapshot?> _controller;
  final WalletSnapshot? Function() _read;
  final _Slot slot;
  @override
  final int generation;
  WalletSnapshot? _last;
  bool _replayed = false;

  _SnapshotSubscriber(this._controller, this._read, this.slot, this.generation);

  @override
  void changed() {
    final value = _read();
    if (_replayed && identical(_last, value)) return;
    _last = value;
    _replayed = true;
    _controller.add(value);
  }

  @override
  void close() {
    slot.listeners.remove(this);
    changed();
    unawaited(_controller.close());
  }
}

/// Reads a slot's current snapshot. `now` is a pure projection; [onDemand] runs
/// when a value is requested and only schedules work, never inline.
final class _Projection<D extends Object> implements Observed<WalletValue<D>> {
  final WalletProjections _owner;
  final _Slot _slot;
  final int _generation;
  final Result<D, SyncFailure>? Function(MappedWalletSnapshot, _Slot) _select;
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

  @override
  int get generation => _projection._generation;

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
