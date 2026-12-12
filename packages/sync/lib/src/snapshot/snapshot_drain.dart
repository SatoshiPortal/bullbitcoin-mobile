import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart'
    show WalletCatalogueSignal, WalletCatalogueStamp;

import '../domain/ports/wallet_catalog_port.dart';
import '../domain/sync_failure.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import 'snapshot_loader.dart';
import 'snapshot_types.dart';

/// Per-wallet queue, coalescing, drain, admission-watch, and invalidation
/// mechanics for [SnapshotStore].
final class SnapshotDrain {
  final SnapshotLoader _loader;
  final WalletCatalogPort? Function(WalletCatalogueStamp)? _bindCatalogue;
  final SnapshotSlot Function(WalletKey) _slot;
  final SnapshotSlot? Function(WalletKey) _slotIfPresent;

  SnapshotDrain(
    this._loader,
    this._bindCatalogue,
    this._slot,
    this._slotIfPresent,
  );

  WalletCatalogueSignal? get _catalogueSignal => _loader.catalogueSignal;
  bool get _closed => _loader.isClosed();

  bool rememberRefresh(
    SnapshotSlot slot,
    WalletCatalogueStamp? catalogue, {
    required bool independent,
  }) {
    if (!independent) {
      if (slot.drain == null) return false;
      final scope = slot.drainScope;
      final sameScope =
          scope != null && sameCatalogue(scope.catalogue, catalogue);
      if (!sameScope &&
          !slot.loads.any((r) => sameCatalogue(r.catalogue, catalogue))) {
        return false;
      }
    }
    slot.pendingRefresh = SnapshotFrameRefresh(catalogue);
    return true;
  }

  Future<void> schedule(WalletKey key, SnapshotSlot slot) {
    // Withdraw freezes at drain ingress so an in-flight candidate cannot undo it.
    final policy = _loader.policy();
    if (policy.snapshot == null && grantIsCurrent(slot)) {
      slot.applyFreezeWithdrawal(policy);
    }
    return slot.drain ??= Future<void>.microtask(() => drain(key, slot));
  }

  /// Waits for an already requested publication, without scheduling a load.
  Future<void> settlePublication(WalletKey key) =>
      _slotIfPresent(key)?.drain ?? Future.value();

  Future<void> drain(WalletKey key, SnapshotSlot slot) async {
    try {
      while (!_closed) {
        final refresh = slot.pendingRefresh;
        final requests = slot.loads.toList();
        final resume = slot.publicationWake?.ready == true
            ? slot.publicationWake
            : null;
        final restore = slot.coldPublication?.ready == true
            ? slot.coldPublication
            : null;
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
          await _rebuild(key, slot, requests, refresh, resume, restore);
        } on Object catch (error, stack) {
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
        slot.failQueuedLoads();
      } else if (slot.hasPendingWork) {
        unawaited(schedule(key, slot));
      }
    }
  }

  Future<SnapshotLoadResult> enqueue(
    WalletKey key,
    WalletLifecycleToken lifecycle, {
    WalletCatalogueStamp? catalogue,
    bool restores = false,
  }) {
    if (_closed) return Future.value(const Err(SyncClosedFailure()));
    if (lifecycle.key != key) {
      return Future.value(const Err(SyncNotFoundFailure()));
    }
    final signal = _catalogueSignal;
    final stamp = catalogue ?? signal?.capture();
    if (signal != null && (stamp == null || !signal.isCurrent(stamp))) {
      return Future.value(const Err(SyncClosedFailure()));
    }
    final slot = _slot(key);
    final request = SnapshotLoadRequest(lifecycle, stamp, restores: restores);
    slot.loads.add(request);
    unawaited(schedule(key, slot));
    return request.settled.future;
  }

  bool _currentCatalogue(
    SnapshotSlot slot,
    WalletCatalogueStamp? catalogue,
    ColdSnapshotPublication? pendingRestore,
  ) {
    if (_closed) return false;
    if (catalogue == null || _catalogueSignal?.isCurrent(catalogue) == true) {
      return true;
    }
    final latest = _catalogueSignal?.capture();
    slot.discardColdPublicationOutside(latest);
    if (pendingRestore == null && identical(latest?.grant, catalogue.grant)) {
      slot.pendingRefresh = SnapshotFrameRefresh(latest);
    }
    return false;
  }

  Future<void> _rebuild(
    WalletKey key,
    SnapshotSlot slot,
    List<SnapshotLoadRequest> requests,
    SnapshotFrameRefresh? refreshRequest,
    SnapshotPublicationWake? wake,
    ColdSnapshotPublication? restore,
  ) async {
    discardRevoked(slot);
    final catalogue = _catalogueSignal?.capture();
    final refresh =
        refreshRequest != null &&
        sameCatalogue(refreshRequest.catalogue, catalogue);
    slot.discardColdPublicationOutside(catalogue);
    final bound = catalogue == null ? null : _bindCatalogue?.call(catalogue);
    final boundMissing = _catalogueSignal != null && bound == null;
    final active = slot.filterActiveLoads(
      requests,
      catalogue,
      boundMissing: boundMissing,
    );
    if (boundMissing) return;
    final pendingWake = wake != null && sameCatalogue(wake.catalogue, catalogue)
        ? wake
        : null;
    final pendingRestore = identical(restore, slot.coldPublication)
        ? restore
        : null;
    if (!refresh &&
        active.isEmpty &&
        pendingWake == null &&
        pendingRestore == null) {
      return;
    }
    slot.drainScope = SnapshotFrameRefresh(catalogue);
    slot.rememberColdPublication(active);
    bool currentCatalogue() =>
        _currentCatalogue(slot, catalogue, pendingRestore);

    final state = await _loader.revisions.read(key);
    if (!currentCatalogue()) {
      return slot.completeLoads(active, const Err(SyncClosedFailure()));
    }
    if (state case Err(:final failure)) {
      if (failure is SyncNotFoundFailure) invalidate(slot, failure);
      if (failure is! SyncBusyFailure) slot.clearCold();
      return slot.completeLoads(active, Err(failure));
    }
    final initial = (state as Ok<WalletRevisionState, SyncFailure>).value;
    invalidateLifecycle(slot, initial);
    final lifecycle = internalWalletRevisionLifecycle(initial.stamp);
    if (initial.lifecycle == WalletLifecycle.deleted ||
        initial.stamp.key != key) {
      slot.clearCold();
      return slot.completeLoads(active, const Err(SyncNotFoundFailure()));
    }
    final explicit = active.any((r) => r.lifecycle == lifecycle);
    if (slot.coldPublication?.lifecycle != lifecycle) slot.clearCold();
    if (explicit) slot.rememberColdPublication(active, lifecycle);
    final resumed =
        pendingWake?.lifecycle == lifecycle ||
        (pendingRestore?.lifecycle == lifecycle &&
            identical(slot.coldPublication, pendingRestore));
    if (!refresh && !explicit && !resumed) {
      return slot.completeLoads(active, const Err(SyncNotFoundFailure()));
    }
    final epoch = slot.epoch;
    final current = sameCatalogue(slot.snapshotCatalogue, catalogue)
        ? slot.snapshot
        : null;
    final heldBySync =
        current != null &&
        _loader.admitSyncFrame?.call(current.revision) == true;
    if (initial.lifecycle == WalletLifecycle.pendingWrite &&
        (heldBySync || !explicit)) {
      markStale(slot);
      if (!explicit) {
        return slot.completeLoads(active, const Err(SyncNotFoundFailure()));
      }
      final settled = await _loader.revisions.read(key);
      if (!currentCatalogue()) {
        return slot.completeLoads(active, const Err(SyncClosedFailure()));
      }
      if (settled case Ok(:final value)) {
        invalidateLifecycle(slot, value);
        if (value.lifecycle == WalletLifecycle.active) {
          slot.pendingRefresh = SnapshotFrameRefresh(catalogue);
        }
      }
      final canKeep = switch (settled) {
        Ok(:final value)
            when value.lifecycle == WalletLifecycle.active &&
                value.stamp == current?.revision =>
          true,
        Ok(value: WalletRevisionState(lifecycle: WalletLifecycle.pendingWrite))
            when current != null =>
          _loader.admitSyncFrame?.call(current.revision) == true,
        _ => false,
      };
      return slot.completeLoads(
        active,
        slot.epoch == epoch && canKeep && current != null
            ? Ok((snapshot: current, exact: false))
            : Err(slot.failure ?? const SyncBusyFailure()),
        lifecycle: lifecycle,
      );
    }
    final coldDemand =
        explicit ||
        resumed ||
        (refresh && slot.listeners.any((l) => l.lifecycle == lifecycle));
    await _loader.publishFrame(
      SnapshotRebuildPass(
        key,
        slot,
        active,
        catalogue,
        bound,
        initial,
        coldDemand,
        currentCatalogue,
        watchPublicationAdmission,
      ),
    );
  }

  Future<Result<T, SyncFailure>> watchPublicationAdmission<T>(
    SnapshotRebuildPass pass,
    FencedSnapshotSource source,
    bool Function() publicationPending,
    Future<Result<T, SyncFailure>> Function(void Function() arm) attempt,
  ) async {
    final slot = pass.slot;
    final lifecycle = internalWalletRevisionLifecycle(pass.initial.stamp);
    var released = false;
    var busy = false;
    SnapshotPublicationWake? waiting;
    void wake() {
      released = true;
      final entry = waiting;
      if (!busy || entry == null || !identical(slot.publicationWake, entry)) {
        return;
      }
      if (_closed ||
          !sameCatalogue(_catalogueSignal?.capture(), pass.catalogue)) {
        slot.cancelPublicationWake();
        return;
      }
      entry.ready = true;
      unawaited(schedule(pass.key, slot));
    }

    void arm() {
      // Arm at actual admission after async preparation.
      if (slot.publicationWake != null || !publicationPending()) return;
      final cancel = source.watchLeaseRelease(pass.key, wake);
      if (cancel == null) return;
      waiting = SnapshotPublicationWake(pass.catalogue, lifecycle, cancel);
      slot.publicationWake = waiting;
    }

    try {
      final result = await attempt(arm);
      if (result case Err(failure: SyncBusyFailure())) {
        busy = true;
        // Latch release if it beat delivery of Busy.
        if (released) wake();
      }
      return result;
    } finally {
      if (!busy && identical(slot.publicationWake, waiting)) {
        slot.cancelPublicationWake();
      }
    }
  }

  void invalidate(SnapshotSlot slot, SyncFailure failure) =>
      slot.invalidateWith(failure);

  void invalidateLifecycle(SnapshotSlot slot, WalletRevisionState state) {
    if (slot.checkAndRetireLifecycle(state)) {
      invalidate(slot, const SyncNotFoundFailure());
    }
  }

  bool grantIsCurrent(SnapshotSlot slot) {
    final signal = _catalogueSignal;
    return signal == null ||
        identical(signal.capture()?.grant, slot.snapshotCatalogue?.grant);
  }

  bool discardRevoked(SnapshotSlot slot) {
    if (slot.snapshot == null || grantIsCurrent(slot)) return false;
    invalidate(slot, const SyncClosedFailure());
    return true;
  }

  void markStale(SnapshotSlot slot) => slot.markStaleIfPublished();
}
