import 'dart:io';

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
  }) => _hold(
    origins: origins,
    exhaustive: exhaustive,
    body: (held, _) => body(held),
  );

  /// Raw Bitcoin relay has no source wallet. Read every authorized store on
  /// its network, under ordered leases and the freeze queue. Drop the leases
  /// before relay, while the queue still excludes any freeze change.
  Future<Result<T, SyncFailure>> guardRelay<T>({
    required BitcoinNetwork network,
    required FreezeAuthority authority,
    required Future<Result<T, SyncFailure>> Function(Set<Outpoint>) relay,
  }) async {
    var relayStarted = false;
    try {
      return await _hold(
        origins: const {},
        exhaustive: true,
        network: network,
        body: (held, release) async {
          final guarded = await authority.guard<Result<T, SyncFailure>>((
            labels,
          ) async {
            final locks = await held.readLocks();
            release();
            // The held stores are no longer usable after releasing their leases.
            if (locks case Err(:final failure)) return Err(failure);
            final native = (locks as Ok<Set<Outpoint>, SyncFailure>).value;
            relayStarted = true;
            return relay({...labels, ...native});
          });
          return switch (guarded) {
            Ok(:final value) => value,
            Err(:final failure) => Err(failure),
          };
        },
      );
    } on Exception {
      // Admission exceptions are storage failures. Once the relay starts, propagate its exceptions without claiming the send was refused.
      if (relayStarted) rethrow;
      return const Err(SyncStorageFailure());
    }
  }

  Future<Result<T, SyncFailure>> _hold<T>({
    required Set<String> origins,
    required bool exhaustive,
    BitcoinNetwork? network,
    required Future<Result<T, SyncFailure>> Function(
      _HeldStores held,
      void Function() release,
    )
    body,
  }) async {
    if (_closed()) return const Err(SyncClosedFailure());
    final listed = await _catalog.list();
    if (listed case Err(:final failure)) return Err(failure);
    final wallets = <(String, BitcoinWalletDescriptor)>[];
    for (final descriptor
        in (listed as Ok<List<PublicWalletDescriptor>, SyncFailure>).value) {
      if (descriptor is! BitcoinWalletDescriptor ||
          descriptor.key.network is! BitcoinNetwork ||
          (network != null && descriptor.key.network != network)) {
        continue;
      }
      switch (writerLockPath(_session.documentsDirectory, descriptor.key)) {
        case Ok(:final value):
          wallets.add((value, descriptor));
        case Err(:final failure):
          if (network != null) return Err(failure);
      }
    }
    // One lease per physical store, in a single global order.
    wallets.sort((a, b) => a.$1.compareTo(b.$1));
    final held = <_Held>[];
    final leases = <(WalletKey, WriterLock)>[];
    void release() {
      while (leases.isNotEmpty) {
        final (key, lease) = leases.removeLast();
        lease.release();
        // These leases bypass WriterSession.run, including the early release
        // before a raw relay. Wake local readers only after dropping the lock.
        _revisions.onWriteReleased?.call(key);
      }
    }

    try {
      String? previous;
      for (final (path, descriptor) in wallets) {
        if (path == previous) continue;
        previous = path;
        final key = descriptor.key;
        final required = exhaustive || origins.contains(key.id);
        // A pending write can belong to a store with durable locks. Only
        // optional stores may be skipped before taking the lease.
        if (!required && !_active(_revisions.record(key))) continue;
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
        leases.add((key, (acquired as Ok<WriterLock, SyncFailure>).value));
        // Under the lease the record is authoritative.
        final record = _revisions.record(key);
        if (record?.intent != null) {
          // An interrupted write is resumed by the wallet's own next command.
          if (required) return const Err(SyncBusyFailure());
          continue;
        }
        if (record == null) {
          // A catalog entry may not have a store yet. An existing store with
          // no revision, however, must be adopted before changing its freezes.
          if (required &&
              File(nativeWalletStoragePath(_session.documentsDirectory, key))
                  .existsSync()) {
            return const Err(SyncNeedsRepairFailure());
          }
          continue;
        }
        if (record.state.lifecycle == WalletLifecycle.deleted) continue;
        if (!_active(record)) {
          if (required) return Err(SyncNeedsRepairFailure(record.state.stamp));
          continue;
        }
        held.add(_Held(descriptor, record, required: required));
      }
      return await body(
        _HeldStores(held, _session, _revisions, _natives),
        release,
      );
    } finally {
      release();
    }
  }

  bool _active(RevisionRecord? record) =>
      record != null &&
      record.state.lifecycle == WalletLifecycle.active &&
      record.state.initializedSchema == writerSchemaVersion;
}

final class _Held {
  final BitcoinWalletDescriptor descriptor;
  final RevisionRecord record;
  final bool required;

  const _Held(this.descriptor, this.record, {required this.required});
}

final class _HeldStores implements HeldFreezeStores {
  final List<_Held> _stores;
  final WriterSession _session;
  final RevisionStoreDatasource _revisions;
  final NativeSpendSessions _natives;

  _HeldStores(this._stores, this._session, this._revisions, this._natives);

  Future<Result<Set<Outpoint>, SyncFailure>> readLocks() async {
    final locks = <Outpoint>{};
    for (final store in _stores) {
      try {
        final native = await _natives.bitcoin(store.descriptor);
        try {
          locks.addAll(native.lockedOutpoints());
        } finally {
          native.close();
        }
      } on NativeStoreMissing {
        return const Err(SyncNotFoundFailure());
      }
    }
    return Ok(locks);
  }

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
      final key = store.descriptor.key;
      _revisions.begin(key, WriteIntent.load);
      bool? persisted = false;
      try {
        final NativeBitcoinSpend native;
        try {
          native = await _natives.bitcoin(store.descriptor);
        } on NativeStoreMissing {
          if (store.required) return const Err(SyncNotFoundFailure());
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
          // The native commit may succeed even if persist does not return.
          persisted = null;
          persisted = native.persist();
        } finally {
          native.close();
        }
      } on Exception {
        return const Err(SyncStorageFailure());
      } finally {
        if (persisted == true) {
          _session.finish(key);
        } else if (persisted == false) {
          _session.cancelUnchanged(key, store.record);
        }
      }
    }
    return const Ok(null);
  }
}
