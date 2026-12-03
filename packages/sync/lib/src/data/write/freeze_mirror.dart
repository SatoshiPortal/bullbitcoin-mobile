import 'dart:io';

import 'package:primitives/primitives.dart';

import '../../domain/ports/freeze_mirror_port.dart';
import '../../domain/ports/wallet_catalog_port.dart';
import '../../domain/public_wallet_descriptor.dart';
import '../../domain/sync_failure.dart';
import '../lease_diagnostics.dart';
import '../native_store_paths.dart';
import 'datasources/bdk_wallet_store_datasource.dart';
import 'datasources/native_store_errors.dart';
import 'writer_lock.dart';

/// Mirrors the labels store freezes into every existing Bitcoin store.
///
/// The labels store stays the source of truth and the spend policy applies it
/// before coin selection; this keeps BDK's own locks in step for the wallet's
/// other readers and for code that selects coins without the policy. Each
/// store is opened under its writer lease, so no sync or spend can interleave.
///
/// A release stops at the first store it cannot open, after unlocking the
/// stores before it. The authority replays the freezes the labels still hold,
/// so a partial release is never accepted as an unfreeze.
final class BdkFreezeMirror implements FreezeMirrorPort {
  final String documentsDirectory;
  final WalletCatalogPort catalog;

  const BdkFreezeMirror({
    required this.documentsDirectory,
    required this.catalog,
  });

  @override
  Future<Result<void, SyncFailure>> apply(Set<Outpoint> frozen) =>
      _each((store) => store.lockFreezes(frozen));

  @override
  Future<Result<void, SyncFailure>> release(Set<Outpoint> outpoints) =>
      _each((store) => store.releaseFreezes(outpoints));

  Future<Result<void, SyncFailure>> _each(
    void Function(BdkWalletStoreDatasource store) write,
  ) async {
    final listed = await catalog.list();
    if (listed case Err(:final failure)) return Err(failure);
    for (final descriptor
        in (listed as Ok<List<PublicWalletDescriptor>, SyncFailure>).value) {
      if (descriptor is! BitcoinWalletDescriptor) continue;
      final String path;
      try {
        path = nativeWalletStoragePath(documentsDirectory, descriptor.key);
      } on ArgumentError {
        // An unsupported network has no native store to keep in step.
        continue;
      }
      if (!File(path).existsSync()) continue;
      final acquisition = await WriterLock.acquireWriter(
        documentsDirectory,
        descriptor.key,
        diagnostics: LeaseDiagnostics(
          role: LeaseRole.writer,
          intent: LeaseIntent.reconcile,
        ),
      );
      if (acquisition case Err(:final failure)) return Err(failure);
      final lock = (acquisition as Ok<WriterLock, SyncFailure>).value;
      try {
        final store = BdkWalletStoreDatasource.load(path, descriptor);
        try {
          write(store);
        } finally {
          store.close();
        }
      } on NativeStoreMissing {
        // Removed between the existence check and the lease: no coins to lock.
        continue;
      } on Object {
        return const Err(SyncStorageFailure());
      } finally {
        lock.release();
      }
    }
    return const Ok(null);
  }
}
