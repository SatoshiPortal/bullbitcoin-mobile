import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:rust_bindings/lwk.dart' as lwk;
import 'package:primitives/primitives.dart';

import '../../domain/ports/wallet_catalog_port.dart';
import '../../domain/public_wallet_descriptor.dart';
import '../../domain/sync_failure.dart';
import '../../domain/wallet_key.dart';
import '../../domain/wallet_values.dart';
import '../wallet_projections.dart';
import '../write/datasources/native_store_errors.dart';
import '../write/writer_lock.dart';
import 'wallet_snapshot_mapper.dart';
import 'wallet_snapshot_reader.dart';

/// Published snapshots from the shared reader: hydration under its brief admission, then
/// mapping after the lease is released. A revision already mapped is reused,
/// whatever status it is published with.
final class NativeSnapshotSource implements FencedSnapshotSource {
  final WalletSnapshotReader _reader;
  final WalletCatalogPort _catalog;

  NativeSnapshotSource(this._reader, this._catalog);

  @override
  void Function()? watchLeaseRelease(WalletKey key, void Function() wake) =>
      WriterLock.watchLocalRelease(_reader.documentsDirectory, key, wake);

  @override
  Future<Result<LoadedSnapshot, SyncFailure>> load(
    WalletKey key,
    MappedWalletSnapshot? current,
  ) async =>
      (await loadFenced(key, current, null)).map((value) => value.loaded);

  @override
  Future<Result<FencedSnapshot, SyncFailure>> loadFenced(
    WalletKey key,
    MappedWalletSnapshot? current,
    WalletCatalogPort? catalogue, {
    void Function()? beforeAdmission,
  }) async {
    final PublicWalletDescriptor descriptor;
    switch (await (catalogue ?? _catalog).find(key)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value) when value.key != key:
        return const Err(SyncInvalidCatalogFailure());
      case Ok(:final value):
        descriptor = value;
    }
    switch (await _reader.readDescriptor(
      descriptor,
      beforeAdmission: beforeAdmission,
    )) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final snapshot):
        if (!snapshot.admitted) return const Err(SyncBusyFailure());
        final revision = snapshot.revision;
        try {
          final data = current != null && current.revision == snapshot.revision
              ? current.data
              : switch (snapshot.wallet) {
                  final bdk.Wallet wallet => bitcoinSnapshotData(
                    wallet,
                    snapshot.revision,
                  ),
                  final lwk.Wallet wallet => await liquidSnapshotData(
                    wallet,
                    snapshot.revision,
                  ),
                  _ => null,
                };
          if (data == null) return const Err(SyncInvalidCatalogFailure());
          return Ok((
            loaded: (
              snapshot:
                  current != null &&
                      identical(data, current.data) &&
                      current.stale == snapshot.stale
                  ? current
                  : MappedWalletSnapshot(data, stale: snapshot.stale),
              admitted: true,
            ),
            fence: (publish) =>
                _reader.publishUnderLease(descriptor, revision, publish),
          ));
        } on Exception catch (error) {
          return Err(mappingFailure(error));
        }
    }
  }

  @override
  Future<Result<DerivedAddress, SyncFailure>> derive(
    WalletKey key,
    Keychain keychain,
    int index,
  ) async {
    switch (await _reader.read(key, _catalog)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final snapshot):
        try {
          return switch (snapshot.wallet) {
            final bdk.Wallet wallet => Ok(
              bitcoinAddress(wallet, keychain, index),
            ),
            final lwk.Wallet wallet when keychain == Keychain.external => Ok(
              await liquidAddress(wallet, index),
            ),
            final lwk.Wallet _ => const Err(SyncUnsupportedNetworkFailure()),
            _ => const Err(SyncInvalidCatalogFailure()),
          };
        } on Exception catch (error) {
          return Err(mappingFailure(error));
        }
    }
  }
}

/// A native failure while mapping a hydrated wallet: repair only after LWK's
/// status conflict, storage otherwise.
SyncFailure mappingFailure(Exception error) => isLiquidStatusConflict(error)
    ? const SyncNeedsRepairFailure()
    : const SyncStorageFailure();
