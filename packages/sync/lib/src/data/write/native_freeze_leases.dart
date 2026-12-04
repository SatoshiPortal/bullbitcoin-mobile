import 'package:primitives/primitives.dart';

import '../../domain/ports/wallet_catalog_port.dart';
import '../../domain/public_wallet_descriptor.dart';
import '../../domain/sync_failure.dart';
import '../../domain/wallet_key.dart';
import '../../domain/wallet_revision.dart';
import '../datasources/revision_store_datasource.dart';
import '../freeze_authority.dart';
import '../lease_diagnostics.dart';
import '../native_store_paths.dart';
import 'datasources/native_store_errors.dart';
import 'spend/native_spend.dart';
import 'writer_lock.dart';
import 'writer_session.dart';

/// Takes the writer leases a freeze or an unfreeze needs and keeps the
/// native user-freeze locks of the held Bitcoin stores in step with it.
///
/// The leases are acquired here, before the change enters the
/// [FreezeAuthority] queue, in the order of their physical lock paths, so two
/// changes never wait on each other: the single lock order is writer
/// lease(s), then the queue, then a short Labels transaction. A busy required
/// lease is an [Err] before anything is written. Nothing here calls the
/// authority, which would wait for the queue the body runs in.
///
/// Known limit: a wallet outside the catalog the app currently authorizes
/// keeps its own locks until it is next opened and reconciled.
final class NativeFreezeLeases implements FreezeLeases {
  final WriterSession _session;
  final WalletCatalogPort _catalog;
  final NativeSpendSessions _natives;
  final bool Function() _closed;

  NativeFreezeLeases({
    required this._session,
    required this._catalog,
    required this._natives,
    required this._closed,
  });

  RevisionStoreDatasource get _revisions => _session.revisions;

  @override
  Future<Result<T, SyncFailure>> hold<T>({
    required Set<String> origins,
    required bool exhaustive,
    required Future<Result<T, SyncFailure>> Function(HeldFreezeStores held)
    body,
  }) async {
    if (_closed()) return const Err(SyncClosedFailure());
    final listed = await _catalog.list();
    if (listed case Err(:final failure)) return Err(failure);
    final wallets = <(String, BitcoinWalletDescriptor)>[];
    for (final descriptor
        in (listed as Ok<List<PublicWalletDescriptor>, SyncFailure>).value) {
      if (descriptor is! BitcoinWalletDescriptor ||
          descriptor.key.network is! BitcoinNetwork) {
        continue;
      }
      switch (writerLockPath(_session.documentsDirectory, descriptor.key)) {
        case Ok(:final value):
          wallets.add((value, descriptor));
        case Err():
          continue;
      }
    }
    // One lease per physical store, in a single global order.
    wallets.sort((a, b) => a.$1.compareTo(b.$1));
    final held = <_Held>[];
    final leases = <WriterLock>[];
    try {
      String? previous;
      for (final (path, descriptor) in wallets) {
        if (path == previous) continue;
        previous = path;
        final key = descriptor.key;
        final required = exhaustive || origins.contains(key.id);
        if (!_active(key)) continue;
        final trace = LeaseDiagnostics(
          role: LeaseRole.writer,
          intent: LeaseIntent.spend,
          scope: _session.leaseScope,
          sink: _session.diagnostics,
        );
        final acquired = required
            ? await WriterLock.acquireWriter(
                _session.documentsDirectory,
                key,
                diagnostics: trace,
              )
            : WriterLock.acquire(
                _session.documentsDirectory,
                key,
                diagnostics: trace,
              );
        if (acquired case Err(:final failure)) {
          if (required) return Err(failure);
          continue;
        }
        leases.add((acquired as Ok<WriterLock, SyncFailure>).value);
        // Under the lease the record is authoritative.
        if (!_active(key)) continue;
        final record = _revisions.record(key);
        if (record == null || record.intent != null) {
          // An interrupted write is resumed by the wallet's own next command.
          if (required) return const Err(SyncBusyFailure());
          continue;
        }
        held.add(_Held(key, descriptor));
      }
      return await body(_HeldStores(held, _session, _revisions, _natives));
    } finally {
      for (final lease in leases.reversed) {
        lease.release();
      }
    }
  }

  bool _active(WalletKey key) {
    final record = _revisions.record(key);
    return record != null &&
        record.state.lifecycle == WalletLifecycle.active &&
        record.state.initializedSchema == writerSchemaVersion;
  }
}

final class _Held {
  final WalletKey key;
  final BitcoinWalletDescriptor descriptor;

  const _Held(this.key, this.descriptor);
}

final class _HeldStores implements HeldFreezeStores {
  final List<_Held> _stores;
  final WriterSession _session;
  final RevisionStoreDatasource _revisions;
  final NativeSpendSessions _natives;

  _HeldStores(this._stores, this._session, this._revisions, this._natives);

  @override
  Future<Result<void, SyncFailure>> lock(Set<Outpoint> outpoints) =>
      _apply(outpoints, lock: true);

  @override
  Future<Result<void, SyncFailure>> unlock(Set<Outpoint> outpoints) =>
      _apply(outpoints, lock: false);

  /// Each store is a command of the writer: durable intent, a native wallet
  /// opened for it alone, persistence, then the revision.
  Future<Result<void, SyncFailure>> _apply(
    Set<Outpoint> outpoints, {
    required bool lock,
  }) async {
    for (final store in _stores) {
      final key = store.key;
      final record = _revisions.record(key);
      if (record == null) continue;
      _revisions.begin(key, WriteIntent.load);
      var persisted = false;
      try {
        final NativeBitcoinSpend native;
        try {
          native = await _natives.bitcoin(store.descriptor);
        } on NativeStoreMissing {
          continue;
        }
        try {
          final locked = native.lockedOutpoints();
          final owned = lock ? native.ownedOutputs() : const <Outpoint>{};
          for (final outpoint in outpoints) {
            if (lock) {
              if (owned.contains(outpoint) && !locked.contains(outpoint)) {
                native.lock(outpoint);
              }
            } else if (locked.contains(outpoint)) {
              native.unlock(outpoint);
            }
          }
          persisted = native.persist();
        } finally {
          native.close();
        }
      } on Exception {
        return const Err(SyncStorageFailure());
      } finally {
        if (persisted) {
          _session.finish(key);
        } else {
          _session.cancelUnchanged(key, record);
        }
      }
    }
    return const Ok(null);
  }
}
