import 'dart:async';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart'
    show WalletCatalogueSignal, WalletCatalogueStamp;

import '../domain/ports/wallet_catalog_port.dart';
import '../domain/ports/wallet_revision_reader_port.dart';
import '../domain/sync_failure.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import '../domain/wallet_snapshot.dart';
import '../domain/wallet_values.dart';
import '../writer/freeze_authority.dart';
import 'snapshot_loader.dart';

typedef _LoadResult = SnapshotLoadResult;

typedef _Policy = ({FreezeSnapshot? snapshot, SyncFailure? failure});

bool _samePolicy(_Policy a, _Policy b) =>
    identical(a.snapshot, b.snapshot) &&
    a.failure.runtimeType == b.failure.runtimeType;

/// The only installed pointer. Public snapshot reads share its native facts
/// along with the matching coin freeze partition.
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
  final WalletLifecycleToken lifecycle;
  final WalletCatalogueStamp? catalogue;
  final bool restores;
  final settled = Completer<_LoadResult>();

  _LoadRequest(this.lifecycle, this.catalogue, {required this.restores});
}

/// A pending refresh and the catalogue under which it was accepted.
/// A null catalogue represents the unbound scope, not a missing request.
final class _FrameRefresh {
  final WalletCatalogueStamp? catalogue;

  const _FrameRefresh(this.catalogue);
}

/// The published [WalletSnapshot] values of every wallet in this isolate.
///
/// A slot holds one immutable snapshot. Publication builds the whole snapshot,
/// then assigns the slot's pointer once, then notifies: every `now` read
/// without an await in between sees the same snapshot.
///
/// After a commit elsewhere, the revision reader emits on [changes] when it
/// finds a new state, and `SyncSetup.refreshLocalState` re-reads it
/// after every worker outcome. A change for a wallet that has a snapshot or
/// subscribers schedules a reload here.
final class SnapshotStore {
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

  SnapshotStore({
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
        if (wake != null && !sameCatalogue(wake.catalogue, catalogue)) {
          slot.cancelPublicationWake();
        }
        if (_discardRevoked(slot)) continue;
        if (slot.snapshot != null &&
            !sameCatalogue(slot.snapshotCatalogue, catalogue)) {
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

  /// The active revision of [key], from revision metadata only.
  Future<Result<WalletRevision, SyncFailure>> revision(WalletKey key) async {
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
      Ok(:final value) => Ok(value.stamp),
      Err(:final failure) => Err(failure),
    };
  }

  // Revision reads and address derivations run outside the per-wallet queue.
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
    WalletLifecycleToken lifecycle, {
    WalletCatalogueStamp? catalogue,
  }) async => switch (await _enqueue(
    key,
    lifecycle,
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
      if (sameCatalogue(demand.catalogue, catalogue)) {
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
    // Without independent interest, only work admitted to this catalogue can
    // authorize another pass.
    if (!independent) {
      if (slot.drain == null) return false;
      final scope = slot.drainScope;
      final sameScope =
          scope != null && sameCatalogue(scope.catalogue, catalogue);
      if (!sameScope &&
          !slot.loads.any(
            (request) => sameCatalogue(request.catalogue, catalogue),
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
    WalletLifecycleToken lifecycle, {
    WalletCatalogueStamp? catalogue,
    bool restores = false,
  }) {
    if (_closed) return Future.value(const Err(SyncClosedFailure()));
    if (lifecycle.key != key) {
      return Future.value(const Err(SyncNotFoundFailure()));
    }
    final signal = catalogueSignal;
    final stamp = catalogue ?? signal?.capture();
    if (signal != null && (stamp == null || !signal.isCurrent(stamp))) {
      return Future.value(const Err(SyncClosedFailure()));
    }
    final slot = _slot(key);
    final request = _LoadRequest(lifecycle, stamp, restores: restores);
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
    // A later listener or grant does not authorize a signal received under a
    // different catalogue.
    final refresh =
        refreshRequest != null &&
        sameCatalogue(refreshRequest.catalogue, catalogue);
    slot.discardColdPublicationOutside(catalogue);
    final bound = catalogue == null ? null : bindCatalogue?.call(catalogue);
    final active = <_LoadRequest>[];
    for (final request in requests) {
      if ((catalogueSignal != null && bound == null) ||
          !sameCatalogue(request.catalogue, catalogue)) {
        request.settled.complete(const Err(SyncClosedFailure()));
      } else {
        active.add(request);
      }
    }
    final pendingWake = wake != null && sameCatalogue(wake.catalogue, catalogue)
        ? wake
        : null;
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

    void rememberColdPublication([WalletLifecycleToken? lifecycle]) {
      if (slot.snapshot != null) return;
      // Capture demand before reading: a writer can release before the failed
      // attempt delivers Busy. The record does not schedule anything until an
      // independent release or refresh arrives.
      for (final request in active) {
        if (!request.restores ||
            (lifecycle != null && lifecycle != request.lifecycle)) {
          continue;
        }
        final pending = slot.coldPublication;
        if (pending == null ||
            internalWalletLifecycleGeneration(pending.lifecycle) <
                internalWalletLifecycleGeneration(request.lifecycle)) {
          slot.coldPublication = _ColdPublication(
            request.catalogue,
            request.lifecycle,
          );
        }
      }
    }

    rememberColdPublication();
    void complete(_LoadResult result, {WalletLifecycleToken? lifecycle}) {
      for (final request in active) {
        if (request.settled.isCompleted) continue;
        request.settled.complete(
          lifecycle == null || request.lifecycle == lifecycle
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
    final lifecycle = internalWalletRevisionLifecycle(initial.stamp);
    if (initial.lifecycle == WalletLifecycle.deleted ||
        initial.stamp.key != key) {
      slot.coldPublication = null;
      complete(const Err(SyncNotFoundFailure()));
      return;
    }
    final explicit = active.any((request) => request.lifecycle == lifecycle);
    if (slot.coldPublication case final cold?
        when cold.lifecycle != lifecycle) {
      slot.coldPublication = null;
    }
    if (explicit) rememberColdPublication(lifecycle);
    final resumed =
        pendingWake?.lifecycle == lifecycle ||
        (pendingRestore?.lifecycle == lifecycle &&
            identical(slot.coldPublication, pendingRestore));
    if (!refresh && !explicit && !resumed) {
      complete(const Err(SyncNotFoundFailure()));
      return;
    }
    final epoch = slot.epoch;
    final current = sameCatalogue(slot.snapshotCatalogue, catalogue)
        ? slot.snapshot
        : null;
    final pending = initial.lifecycle == WalletLifecycle.pendingWrite;
    final heldBySync =
        current != null && admitSyncFrame?.call(current.revision) == true;
    if (pending && (heldBySync || !explicit)) {
      _markStale(slot);
      if (!explicit) {
        complete(const Err(SyncNotFoundFailure()));
        return;
      }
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
        lifecycle: lifecycle,
      );
      return;
    }
    final previous = slot.publication;
    bool nativeMatches(
      _Publication published,
      WalletRevision stamp,
      bool stale,
    ) =>
        sameCatalogue(published.catalogue, catalogue) &&
        published.native.revision == stamp &&
        !slot.heldStale &&
        published.native.stale == stale;

    final coldDemand =
        explicit ||
        resumed ||
        (refresh &&
            slot.listeners.any((listener) => listener.lifecycle == lifecycle));

    // A first publication or an update can be due independently of the result
    // owed to explicit callers.
    bool publicationPending(WalletRevision stamp, bool stale) {
      if (_closed ||
          slot.epoch != epoch ||
          !sameCatalogue(catalogueSignal?.capture(), catalogue)) {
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
        complete(const Err(SyncNotFoundFailure()));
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
        lifecycle,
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
      loaded = await loadSnapshotFromSource(source, key, current, bound);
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
      if (slot.epoch != epoch ||
          internalWalletRevisionLifecycle(committed.stamp) != lifecycle) {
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
            internalWalletRevisionLifecycle(candidate.revision) == lifecycle) {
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
            lifecycle,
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
        slot.notify();
      }
      complete(
        valid ? result : Err(slot.failure ?? const SyncClosedFailure()),
        lifecycle: lifecycle,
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
        complete(Ok((snapshot: current, exact: false)), lifecycle: lifecycle);
        return;
      }
      if (slot.snapshot == null && explicit) {
        slot.failure = failure;
        slot.notify();
      }
    }
    complete(result, lifecycle: lifecycle);
  }

  Future<Result<T, SyncFailure>> _watchPublicationAdmission<T>(
    WalletKey key,
    _Slot slot,
    FencedSnapshotSource source,
    WalletCatalogueStamp? catalogue,
    WalletLifecycleToken lifecycle,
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
      if (_closed || !sameCatalogue(catalogueSignal?.capture(), catalogue)) {
        slot.cancelPublicationWake();
        return;
      }
      // Carry the original fences into the drain rather than minting a new
      // explicit request or following a later grant.
      entry.ready = true;
      unawaited(_schedule(key, slot));
    }

    // Arm at the actual admission, after any async preparation.
    // If release beats delivery of Busy, latch it until the attempt reports its
    // result.
    void arm() {
      if (slot.publicationWake != null || !publicationPending()) return;
      final cancel = source.watchLeaseRelease(key, wake);
      if (cancel == null) return;
      waiting = _PublicationWake(catalogue, lifecycle, cancel);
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

  void _invalidate(_Slot slot, SyncFailure failure) {
    slot.cancelPublicationWake();
    slot.coldPublication = null;
    slot.epoch++;
    slot.publication = null;
    slot.heldStale = false;
    slot.failure = failure;
    slot.notify();
  }

  void _invalidateLifecycle(_Slot slot, WalletRevisionState state) {
    final previous = slot.snapshot?.revision;
    final stamp = state.stamp;
    final stampNumbers = internalWalletRevisionNumbers(stamp);
    final cold = slot.coldPublication;
    if (cold != null &&
        (state.lifecycle == WalletLifecycle.deleted ||
            stampNumbers.generation >
                internalWalletLifecycleGeneration(cold.lifecycle))) {
      slot.coldPublication = null;
    }
    final tracked =
        (previous != null ? internalWalletRevisionLifecycle(previous) : null) ??
        slot.publicationWake?.lifecycle;
    if ((tracked != null &&
            stampNumbers.generation >
                internalWalletLifecycleGeneration(tracked)) ||
        (previous != null &&
            state.lifecycle == WalletLifecycle.deleted &&
            stamp.isAtOrAfter(previous))) {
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
  /// intent.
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

  /// Explicit local derivation; it does not register demand or publish data.
  Future<Result<DerivedAddress, SyncFailure>> deriveAddress(
    WalletKey key,
    WalletLifecycleToken lifecycle,
    Keychain keychain,
    int index,
  ) async {
    if (_closed) return const Err(SyncClosedFailure());
    if (index < 0) return const Err(SyncInvalidAddressFailure());
    final slot = _slots[key];
    if (slot == null || published(key, lifecycle) == null) {
      return const Err(SyncNotFoundFailure());
    }
    final epoch = slot.epoch;
    final catalogue = catalogueSignal?.capture();
    final result = await _trackRead(_source.derive(key, keychain, index));
    final current = await revision(key);
    if (_closed ||
        (catalogue != null &&
            !identical(catalogue.grant, catalogueSignal?.capture()?.grant))) {
      return const Err(SyncClosedFailure());
    }
    return switch (current) {
      Err(:final failure) => Err(failure),
      Ok(:final value)
          when internalWalletRevisionLifecycle(value) == lifecycle &&
              slot.epoch == epoch &&
              published(key, lifecycle) != null =>
        result,
      Ok() => const Err(SyncNotFoundFailure()),
    };
  }

  MappedWalletSnapshot? snapshotOf(WalletKey key) {
    final slot = _slots[key];
    return !_closed && slot != null && _grantIsCurrent(slot)
        ? slot.snapshot
        : null;
  }

  @internal
  bool isStale(WalletKey key) {
    final slot = _slots[key];
    if (_closed || slot == null || !_grantIsCurrent(slot)) return false;
    return slot.heldStale || (slot.snapshot?.stale ?? false);
  }

  WalletSnapshot? published(WalletKey key, WalletLifecycleToken lifecycle) {
    final slot = _slots[key];
    final publication = slot?.publication;
    final publishedRevision = publication?.native.revision;
    return !_closed &&
            slot != null &&
            publishedRevision != null &&
            internalWalletRevisionLifecycle(publishedRevision) == lifecycle &&
            _grantIsCurrent(slot)
        ? publication?.value
        : null;
  }

  Stream<WalletSnapshot?> snapshots(
    WalletKey key,
    WalletLifecycleToken lifecycle,
  ) {
    late final StreamController<WalletSnapshot?> controller;
    late final _SnapshotSubscriber subscriber;
    controller = StreamController<WalletSnapshot?>(
      onListen: () {
        final slot = _slot(key);
        subscriber = _SnapshotSubscriber(
          controller,
          () => published(key, lifecycle),
          slot,
          lifecycle,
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

final class _ColdPublication {
  final WalletCatalogueStamp? catalogue;
  final WalletLifecycleToken lifecycle;
  bool ready = false;

  _ColdPublication(this.catalogue, this.lifecycle);
}

final class _PublicationWake {
  final WalletCatalogueStamp? catalogue;
  final WalletLifecycleToken lifecycle;
  final void Function() cancel;
  bool ready = false;

  _PublicationWake(this.catalogue, this.lifecycle, this.cancel);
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
  final listeners = <_SnapshotSubscriber>{};

  void cancelPublicationWake() {
    publicationWake?.cancel();
    publicationWake = null;
  }

  void discardColdPublicationOutside(WalletCatalogueStamp? catalogue) {
    final pending = coldPublication;
    if (pending != null && !sameCatalogue(pending.catalogue, catalogue)) {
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

final class _SnapshotSubscriber {
  final StreamController<WalletSnapshot?> _controller;
  final WalletSnapshot? Function() _read;
  final _Slot slot;
  final WalletLifecycleToken lifecycle;
  WalletSnapshot? _last;
  bool _replayed = false;

  _SnapshotSubscriber(this._controller, this._read, this.slot, this.lifecycle);

  void changed() {
    final value = _read();
    if (_replayed && identical(_last, value)) return;
    _last = value;
    _replayed = true;
    _controller.add(value);
  }

  void close() {
    slot.listeners.remove(this);
    changed();
    unawaited(_controller.close());
  }
}
