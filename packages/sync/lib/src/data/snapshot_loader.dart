import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart' show WalletCatalogueStamp;

import '../domain/ports/wallet_catalog_port.dart';
import '../domain/sync_failure.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import '../domain/wallet_snapshot.dart';
import '../domain/wallet_values.dart';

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

typedef SnapshotLoadResult =
    Result<({MappedWalletSnapshot snapshot, bool exact}), SyncFailure>;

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
