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
import 'snapshot_types.dart';

/// Everything one revision of a wallet publishes, mapped once from the native
/// handle and reused for every status that revision is later published with.
/// Kept internal; consumers see the public snapshot.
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

  /// [beforeAdmission] runs synchronously just before the hydration lease, not
  /// before asynchronous preparation.
  Future<Result<FencedSnapshot, SyncFailure>> loadFenced(
    WalletKey key,
    MappedWalletSnapshot? current,
    WalletCatalogPort? catalogue, {
    void Function()? beforeAdmission,
  });
}

bool sameCatalogue(WalletCatalogueStamp? a, WalletCatalogueStamp? b) =>
    a == null || b == null
    ? a == b
    : identical(a.grant, b.grant) && a.generation == b.generation;

/// Hydrates a snapshot from [source] using a bound catalogue when available.
Future<Result<LoadedSnapshot, SyncFailure>> loadSnapshotFromSource(
  SnapshotSource source,
  WalletKey key,
  MappedWalletSnapshot? current,
  WalletCatalogPort? bound,
) => bound != null && source is CatalogueSnapshotSource
    ? source.loadFrom(key, current, bound)
    : source.load(key, current);

/// Evaluates frame freshness, loads candidates from [SnapshotSource], and
/// installs fenced or direct [SnapshotPublication] values.
final class SnapshotLoader {
  final WalletRevisionReaderPort revisions;
  final SnapshotSource _source;
  final FreezePolicy _freezes;
  final WalletCatalogueSignal? catalogueSignal;
  final bool Function(WalletRevision)? admitSyncFrame;
  final bool Function() isClosed;

  SnapshotLoader(
    this.revisions,
    this._source,
    this._freezes,
    this.catalogueSignal,
    this.admitSyncFrame,
    this.isClosed,
  );

  SnapshotPolicy policy() =>
      (snapshot: _freezes.snapshot, failure: _freezes.failure);

  Future<void> publishFrame(SnapshotRebuildPass pass) async {
    final slot = pass.slot;
    final key = pass.key;
    final cat = pass.catalogue;
    final initial = pass.initial;
    final epoch = slot.epoch;
    final lifecycle = internalWalletRevisionLifecycle(initial.stamp);
    final explicit = pass.active.any((r) => r.lifecycle == lifecycle);
    final current = sameCatalogue(slot.snapshotCatalogue, cat)
        ? slot.snapshot
        : null;
    final previous = slot.publication;
    void complete(SnapshotLoadResult r, [WalletLifecycleToken? lc]) =>
        slot.completeLoads(pass.active, r, lifecycle: lc);
    bool nativeMatches(SnapshotPublication p, WalletRevision s, bool stale) =>
        sameCatalogue(p.catalogue, cat) &&
        p.native.revision == s &&
        !slot.heldStale &&
        p.native.stale == stale;
    bool publicationPending(WalletRevision stamp, bool stale) {
      if (isClosed() ||
          slot.epoch != epoch ||
          !sameCatalogue(catalogueSignal?.capture(), cat)) {
        return false;
      }
      final pub = slot.publication;
      return pub == null
          ? pass.coldDemand
          : !nativeMatches(pub, stamp, stale) ||
                !sameSnapshotPolicy(pub.policy, policy());
    }

    final policyOnly =
        !explicit &&
        previous != null &&
        nativeMatches(previous, initial.stamp, initial.syncFailed);
    final source = _source;
    SnapshotPublicationFence? fence;
    final Result<LoadedSnapshot, SyncFailure> loaded;
    if (policyOnly) {
      if (slot.publicationWake != null ||
          !publicationPending(initial.stamp, initial.syncFailed)) {
        return complete(const Err(SyncNotFoundFailure()));
      }
      loaded = Ok((snapshot: previous.native, admitted: true));
      fence = previous.fence;
    } else if (source is FencedSnapshotSource) {
      final mapped = await pass.watchPublicationAdmission(
        pass,
        source,
        () => publicationPending(initial.stamp, initial.syncFailed),
        (arm) =>
            source.loadFenced(key, current, pass.bound, beforeAdmission: arm),
      );
      loaded = mapped.map((v) {
        fence = v.fence;
        return v.loaded;
      });
    } else {
      loaded = await loadSnapshotFromSource(source, key, current, pass.bound);
    }
    if (!pass.currentCatalogue()) {
      return complete(const Err(SyncClosedFailure()));
    }

    WalletRevisionState? witnessed;
    var changed = false;
    var retryPolicy = false;
    SnapshotLoadResult install(
      WalletRevisionState committed,
      MappedWalletSnapshot candidate,
      WalletSnapshot value,
      SnapshotPolicy activePolicy,
    ) {
      // No await from final checks until the pointer is installed.
      witnessed = committed;
      if (!pass.currentCatalogue()) return const Err(SyncClosedFailure());
      if (slot.epoch != epoch ||
          internalWalletRevisionLifecycle(committed.stamp) != lifecycle) {
        return Err(slot.failure ?? const SyncNotFoundFailure());
      }
      if (committed.lifecycle != WalletLifecycle.active ||
          committed.stamp != candidate.revision) {
        return const Err(SyncBusyFailure());
      }
      if (!sameSnapshotPolicy(activePolicy, policy())) {
        retryPolicy = true;
        return const Err(SyncBusyFailure());
      }
      final installed = slot.installPublication(
        cat,
        candidate,
        value,
        activePolicy,
        fence,
        committed.syncFailed,
      );
      changed = installed.changed;
      return Ok((snapshot: installed.snapshot, exact: true));
    }

    SnapshotLoadResult result;
    if (loaded case Ok(value: (snapshot: final candidate, admitted: true))
        when candidate.revision.key == key &&
            internalWalletRevisionLifecycle(candidate.revision) == lifecycle) {
      do {
        retryPolicy = false;
        final activePolicy = policy();
        final value = SnapshotPublication.view(
          candidate.data,
          activePolicy,
          slot.publication,
        );
        SnapshotLoadResult publish(WalletRevisionState s) =>
            install(s, candidate, value, activePolicy);
        final activeFence = fence;
        if (activeFence == null) {
          result = (await revisions.read(key)).fold(publish, Err.new);
        } else if (source is FencedSnapshotSource) {
          result = await pass.watchPublicationAdmission(
            pass,
            source,
            () => publicationPending(candidate.revision, candidate.stale),
            (arm) {
              arm();
              return activeFence(publish);
            },
          );
        } else {
          result = await activeFence(publish);
        }
      } while (retryPolicy && pass.currentCatalogue() && slot.epoch == epoch);
    } else {
      result = loaded.fold((_) => const Err(SyncBusyFailure()), Err.new);
    }

    if (result is Ok) {
      final valid = pass.currentCatalogue() && slot.epoch == epoch;
      if (valid && changed) slot.notify();
      return complete(
        valid ? result : Err(slot.failure ?? const SyncClosedFailure()),
        lifecycle,
      );
    }
    final settled = witnessed == null ? await revisions.read(key) : null;
    if (!pass.currentCatalogue()) {
      return complete(const Err(SyncClosedFailure()));
    }
    if (settled case Err(failure: SyncNotFoundFailure())) {
      slot.clearWakeAndCold();
    }
    final committed =
        witnessed ??
        (settled is Ok<WalletRevisionState, SyncFailure>
            ? settled.value
            : null);
    if (committed != null) {
      if (slot.checkAndRetireLifecycle(committed)) {
        slot.invalidateWith(const SyncNotFoundFailure());
      }
      if (committed.lifecycle == WalletLifecycle.pendingWrite) {
        slot.markStaleIfPublished();
      } else if (committed.lifecycle == WalletLifecycle.active &&
          committed.stamp != initial.stamp) {
        slot.pendingRefresh = SnapshotFrameRefresh(cat);
      }
    }
    if (slot.epoch != epoch) {
      return complete(Err(slot.failure ?? const SyncNotFoundFailure()));
    }
    if (result case Err(:final failure)) {
      if (failure is SyncNotFoundFailure) slot.cancelPublicationWake();
      if (failure is! SyncBusyFailure) slot.clearCold();
      if (failure is SyncBusyFailure &&
          current != null &&
          admitSyncFrame?.call(current.revision) == true) {
        return complete(Ok((snapshot: current, exact: false)), lifecycle);
      }
      if (slot.snapshot == null && explicit) {
        slot.failure = failure;
        slot.notify();
      }
    }
    complete(result, lifecycle);
  }
}
