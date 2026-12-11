import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart' show WalletCatalogueStamp;

import '../domain/ports/wallet_catalog_port.dart';
import '../domain/sync_failure.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import '../domain/wallet_snapshot.dart';
import '../writer/freeze_authority.dart';
import 'snapshot_loader.dart';

typedef SnapshotLoadResult =
    Result<({MappedWalletSnapshot snapshot, bool exact}), SyncFailure>;

typedef SnapshotPolicy = ({FreezeSnapshot? snapshot, SyncFailure? failure});

bool sameSnapshotPolicy(SnapshotPolicy a, SnapshotPolicy b) =>
    identical(a.snapshot, b.snapshot) &&
    a.failure.runtimeType == b.failure.runtimeType;

/// The only installed pointer. Public snapshot reads share its native facts
/// along with the matching coin freeze partition.
final class SnapshotPublication {
  final MappedWalletSnapshot native;
  final WalletSnapshot value;
  final WalletCatalogueStamp? catalogue;
  final SnapshotPolicy policy;
  final SnapshotPublicationFence? fence;

  const SnapshotPublication(
    this.native,
    this.value,
    this.catalogue,
    this.policy,
    this.fence,
  );

  static WalletSnapshot view(
    WalletSnapshotData facts,
    SnapshotPolicy policy,
    SnapshotPublication? previous,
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

final class SnapshotLoadRequest {
  final WalletLifecycleToken lifecycle;
  final WalletCatalogueStamp? catalogue;
  final bool restores;
  final settled = Completer<SnapshotLoadResult>();

  SnapshotLoadRequest(this.lifecycle, this.catalogue, {required this.restores});
}

/// A pending refresh and the catalogue under which it was accepted.
/// A null catalogue represents the unbound scope, not a missing request.
final class SnapshotFrameRefresh {
  final WalletCatalogueStamp? catalogue;

  const SnapshotFrameRefresh(this.catalogue);
}

final class ColdSnapshotPublication {
  final WalletCatalogueStamp? catalogue;
  final WalletLifecycleToken lifecycle;
  bool ready = false;

  ColdSnapshotPublication(this.catalogue, this.lifecycle);
}

final class SnapshotPublicationWake {
  final WalletCatalogueStamp? catalogue;
  final WalletLifecycleToken lifecycle;
  final void Function() cancel;
  bool ready = false;

  SnapshotPublicationWake(this.catalogue, this.lifecycle, this.cancel);
}

final class SnapshotSlot {
  SnapshotPublication? publication;

  MappedWalletSnapshot? get snapshot => publication?.native;
  WalletCatalogueStamp? get snapshotCatalogue => publication?.catalogue;

  /// Advanced by every invalidation; a load publishes only if it is unchanged.
  int epoch = 0;
  SyncFailure? failure;
  bool heldStale = false;
  Future<void>? drain;
  SnapshotFrameRefresh? drainScope;
  SnapshotFrameRefresh? pendingRefresh;
  SnapshotPublicationWake? publicationWake;
  ColdSnapshotPublication? coldPublication;
  final loads = <SnapshotLoadRequest>[];
  final listeners = <SnapshotSubscriber>{};

  bool get hasPendingWork =>
      pendingRefresh != null ||
      loads.isNotEmpty ||
      publicationWake?.ready == true ||
      coldPublication?.ready == true;

  void cancelPublicationWake() {
    publicationWake?.cancel();
    publicationWake = null;
  }

  void clearWakeAndCold() {
    cancelPublicationWake();
    coldPublication = null;
  }

  void clearCold() => coldPublication = null;

  void discardColdPublicationOutside(WalletCatalogueStamp? catalogue) {
    final pending = coldPublication;
    if (pending != null && !sameCatalogue(pending.catalogue, catalogue)) {
      coldPublication = null;
    }
  }

  bool checkAndRetireLifecycle(WalletRevisionState state) {
    final prev = snapshot?.revision;
    final gen = internalWalletRevisionNumbers(state.stamp).generation;
    if (coldPublication case final cold?
        when state.lifecycle == WalletLifecycle.deleted ||
            gen > internalWalletLifecycleGeneration(cold.lifecycle)) {
      coldPublication = null;
    }
    final tracked =
        (prev != null ? internalWalletRevisionLifecycle(prev) : null) ??
        publicationWake?.lifecycle;
    return (tracked != null &&
            gen > internalWalletLifecycleGeneration(tracked)) ||
        (prev != null &&
            state.lifecycle == WalletLifecycle.deleted &&
            state.stamp.isAtOrAfter(prev)) ||
        (prev == null &&
            state.lifecycle == WalletLifecycle.deleted &&
            failure is! SyncNotFoundFailure);
  }

  List<SnapshotLoadRequest> filterActiveLoads(
    List<SnapshotLoadRequest> requests,
    WalletCatalogueStamp? catalogue, {
    required bool boundMissing,
  }) {
    if (boundMissing) coldPublication = null;
    final active = <SnapshotLoadRequest>[];
    for (final r in requests) {
      if (boundMissing || !sameCatalogue(r.catalogue, catalogue)) {
        r.settled.complete(const Err(SyncClosedFailure()));
      } else {
        active.add(r);
      }
    }
    return active;
  }

  void applyFreezeWithdrawal(SnapshotPolicy policy) {
    final previous = publication;
    if (previous == null || sameSnapshotPolicy(previous.policy, policy)) return;
    publication = SnapshotPublication(
      previous.native,
      SnapshotPublication.view(previous.native.data, policy, previous),
      previous.catalogue,
      policy,
      previous.fence,
    );
    if (publicationWake?.ready != true) cancelPublicationWake();
    notify();
  }

  ({MappedWalletSnapshot snapshot, bool changed}) installPublication(
    WalletCatalogueStamp? catalogue,
    MappedWalletSnapshot candidate,
    WalletSnapshot value,
    SnapshotPolicy policy,
    SnapshotPublicationFence? fence,
    bool syncFailed,
  ) {
    final next = candidate.stale == syncFailed
        ? candidate
        : MappedWalletSnapshot(candidate.data, stale: syncFailed);
    final changed =
        !identical(next, snapshot) ||
        !identical(value, publication?.value) ||
        !sameSnapshotPolicy(publication?.policy ?? policy, policy) ||
        heldStale;
    clearWakeAndCold();
    publication = SnapshotPublication(next, value, catalogue, policy, fence);
    heldStale = false;
    failure = null;
    return (snapshot: next, changed: changed);
  }

  void invalidateWith(SyncFailure nextFailure) {
    clearWakeAndCold();
    epoch++;
    publication = null;
    heldStale = false;
    failure = nextFailure;
    notify();
  }

  void markStaleIfPublished() {
    if (snapshot == null || heldStale) return;
    heldStale = true;
    notify();
  }

  void rememberColdPublication(
    List<SnapshotLoadRequest> active, [
    WalletLifecycleToken? lifecycle,
  ]) {
    if (snapshot != null) return;
    for (final r in active) {
      if (!r.restores || (lifecycle != null && lifecycle != r.lifecycle)) {
        continue;
      }
      final pending = coldPublication;
      if (pending == null ||
          internalWalletLifecycleGeneration(pending.lifecycle) <
              internalWalletLifecycleGeneration(r.lifecycle)) {
        coldPublication = ColdSnapshotPublication(r.catalogue, r.lifecycle);
      }
    }
  }

  void completeLoads(
    List<SnapshotLoadRequest> active,
    SnapshotLoadResult result, {
    WalletLifecycleToken? lifecycle,
  }) {
    for (final r in active) {
      if (!r.settled.isCompleted) {
        r.settled.complete(
          lifecycle == null || r.lifecycle == lifecycle
              ? result
              : const Err(SyncNotFoundFailure()),
        );
      }
    }
  }

  void failQueuedLoads() {
    for (final r in loads) {
      r.settled.complete(const Err(SyncClosedFailure()));
    }
    loads.clear();
  }

  void notify() {
    for (final l in listeners.toList()) {
      l.changed();
    }
  }

  void closeAll() {
    for (final l in listeners.toList()) {
      l.close();
    }
    listeners.clear();
  }
}

final class SnapshotRebuildPass {
  final WalletKey key;
  final SnapshotSlot slot;
  final List<SnapshotLoadRequest> active;
  final WalletCatalogueStamp? catalogue;
  final WalletCatalogPort? bound;
  final WalletRevisionState initial;
  final bool coldDemand;
  final bool Function() currentCatalogue;
  final Future<Result<T, SyncFailure>> Function<T>(
    SnapshotRebuildPass,
    FencedSnapshotSource,
    bool Function(),
    Future<Result<T, SyncFailure>> Function(void Function()),
  )
  watchPublicationAdmission;

  const SnapshotRebuildPass(
    this.key,
    this.slot,
    this.active,
    this.catalogue,
    this.bound,
    this.initial,
    this.coldDemand,
    this.currentCatalogue,
    this.watchPublicationAdmission,
  );
}

final class SnapshotSubscriber {
  final StreamController<WalletSnapshot?> _controller;
  final WalletSnapshot? Function() _read;
  final SnapshotSlot slot;
  final WalletLifecycleToken lifecycle;
  WalletSnapshot? _last;
  bool _replayed = false;

  SnapshotSubscriber(this._controller, this._read, this.slot, this.lifecycle);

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
