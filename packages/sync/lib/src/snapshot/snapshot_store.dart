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
import 'snapshot_drain.dart';
import 'snapshot_loader.dart';
import 'snapshot_types.dart';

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
  final FreezeAuthority freezes;
  final _slots = <WalletKey, SnapshotSlot>{};
  final WalletCatalogueSignal? catalogueSignal;
  final WalletCatalogPort? Function(WalletCatalogueStamp)? bindCatalogue;

  /// Whether a sync currently holds [WalletRevision]'s exact stamp. Only the
  /// foreground revision store can answer this without exposing writer intents
  /// through the public revision reader port.
  final bool Function(WalletRevision)? admitSyncFrame;

  /// Rechecks whether a pending notification blocks an existing publication.
  final bool Function(WalletRevision)? blocksPublishedFrame;
  final _pendingReads = <Future<void>>{};
  late final SnapshotLoader _loader;
  late final SnapshotDrain _drain;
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
    _loader = SnapshotLoader(
      _revisions,
      _source,
      freezes,
      catalogueSignal,
      admitSyncFrame,
      () => _closed,
    );
    _drain = SnapshotDrain(_loader, bindCatalogue, _slot, (key) => _slots[key]);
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
        if (_drain.discardRevoked(slot)) continue;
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

  SnapshotSlot _slot(WalletKey key) =>
      _slots.putIfAbsent(key, SnapshotSlot.new);

  /// The active revision of [key], from revision metadata only.
  Future<Result<WalletRevision, SyncFailure>> revision(WalletKey key) async {
    if (_closed) return const Err(SyncClosedFailure());
    final result = await _trackRead(_revisions.read(key));
    if (_closed) return const Err(SyncClosedFailure());
    if (result case Ok(:final value)) {
      final slot = _slots[key];
      if (slot != null) _drain.invalidateLifecycle(slot, value);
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
  }) async => switch (await _drain.enqueue(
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
        return _drain.schedule(key, slot);
      }
      slot.coldPublication = null;
    }
    if (!_drain.rememberRefresh(
      slot,
      catalogue,
      independent: slot.snapshot != null || slot.listeners.isNotEmpty,
    )) {
      return Future.value();
    }
    return _drain.schedule(key, slot);
  }

  /// Waits for an already requested publication, without scheduling a load.
  Future<void> settlePublication(WalletKey key) =>
      _drain.settlePublication(key);

  /// Preserves the snapshot, even when a local writer reserves a different
  /// intent.
  @internal
  void markPendingWrite(WalletRevisionState state) {
    final slot = _slots[state.stamp.key];
    if (_closed || slot == null) return;
    _drain.invalidateLifecycle(slot, state);
    final snapshot = slot.snapshot;
    if (snapshot != null &&
        state.lifecycle == WalletLifecycle.pendingWrite &&
        blocksPublishedFrame?.call(snapshot.revision) == true) {
      _drain.markStale(slot);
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
    _drain.invalidateLifecycle(slot, state);
    if (_drain.rememberRefresh(
      slot,
      catalogue,
      independent: interested || slot.listeners.isNotEmpty,
    )) {
      unawaited(_drain.schedule(key, slot));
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
    return !_closed && slot != null && _drain.grantIsCurrent(slot)
        ? slot.snapshot
        : null;
  }

  @internal
  bool isStale(WalletKey key) {
    final slot = _slots[key];
    if (_closed || slot == null || !_drain.grantIsCurrent(slot)) return false;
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
            _drain.grantIsCurrent(slot)
        ? publication?.value
        : null;
  }

  Stream<WalletSnapshot?> snapshots(
    WalletKey key,
    WalletLifecycleToken lifecycle,
  ) {
    late final StreamController<WalletSnapshot?> controller;
    late final SnapshotSubscriber subscriber;
    controller = StreamController<WalletSnapshot?>(
      onListen: () {
        final slot = _slot(key);
        subscriber = SnapshotSubscriber(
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
        _drain.invalidate(slot, const SyncClosedFailure());
        slot.closeAll();
      }
      await Future.wait([
        for (final slot in _slots.values) ?slot.drain,
        ..._pendingReads,
      ]);
    }
  }
}
