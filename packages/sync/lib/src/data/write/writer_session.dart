import 'dart:io';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../domain/native_network_policy.dart';
import '../../domain/ports/wallet_catalog_port.dart';
import '../../domain/public_wallet_descriptor.dart';
import '../../domain/sync_failure.dart';
import '../../domain/wallet_key.dart';
import '../../domain/wallet_revision.dart';
import '../lease_diagnostics.dart';
import '../native_store_paths.dart';
import 'datasources/native_store_errors.dart';
import 'native_write_session.dart';
import '../datasources/revision_store_datasource.dart';
import '../sqlite_wallet_revision_reader.dart';
import '../freeze_authority.dart';
import '../store_identity.dart';
import '../writer_diagnostics.dart';
import 'writer_lock.dart';
import 'writer_sync_operation.dart';

/// The single safety sequence of every native write, read here in order:
/// lock → generation and descriptor (hash against the store) → resume of an
/// interrupted intent → durable intent → native mutation → local broadcast
/// pruning → revision → release, never by timeout. No retry follows a durable
/// or uncertain persist.
///
/// Two entries share it: the app resolves descriptors from its catalog
/// ([WriterSession.app]); the sync worker supplies the descriptor it was given
/// ([WriterSession.worker]). Invoke inside the isolate doing native IO.
final class WriterSession {
  final String documentsDirectory;
  final RevisionStoreDatasource revisions;
  final SqliteWalletRevisionReader reader;
  final NativeWriteSessions sessions;
  final Future<Result<PublicWalletDescriptor, SyncFailure>> Function(WalletKey)
  _resolve;
  final WriterDiagnosticSink diagnostics;
  final bool reportFailures;
  final LeaseScope leaseScope;
  final void Function(WalletKey key)? onSyncSettled;
  final Map<WalletKey, Type> _failures = {};

  /// Only the foreground reads the freezes: a worker never touches labels.
  final FreezeAuthority? _freezes;

  WriterSession.app({
    required this.documentsDirectory,
    required this.revisions,
    required this.reader,
    required this.sessions,
    required WalletCatalogPort catalog,
    this.diagnostics = persistWriterDiagnostic,
    this.reportFailures = true,
    this.leaseScope = LeaseScope.foreground,
    this.onSyncSettled,
    this._freezes,
  }) : _resolve = catalog.find;

  WriterSession.worker({
    required this.documentsDirectory,
    required this.revisions,
    required this.reader,
    required this.sessions,
    required PublicWalletDescriptor descriptor,
    required this.diagnostics,
    required this.leaseScope,
    this.onSyncSettled,
  }) : reportFailures = false,
       _freezes = null,
       _resolve = ((key) async => key == descriptor.key
           ? Ok(descriptor)
           : const Err(SyncNotFoundFailure()));

  /// Creates a store, or adopts an existing one with [existingOnly].
  Future<Result<WriterOutcome, SyncFailure>> create(
    WalletKey key, {
    bool existingOnly = false,
  }) => run(
    key,
    WriteIntent.create,
    () => _create(key, existingOnly: existingOnly),
  );

  /// Acquires [WriterLock], reconciles interrupted writes, persists a
  /// `WriteIntent.delete` tombstone (`generation + 1`) before unlinking native
  /// storage, then commits the tombstone.
  Future<Result<WriterOutcome, SyncFailure>> delete(WalletKey key) => run(
    key,
    WriteIntent.delete,
    () async {
      final record = revisions.record(key);
      if (record != null && record.state.lifecycle == WalletLifecycle.deleted) {
        return WriterUnchanged(record.state.stamp);
      }
      revisions.begin(key, WriteIntent.delete);
      await sessions.delete(key);
      return WriterCommitted(finish(key));
    },
    deleting: true,
  );

  Future<WriterOutcome> _create(
    WalletKey key, {
    required bool existingOnly,
  }) async {
    final old = revisions.record(key);
    if (existingOnly && old?.state.lifecycle == WalletLifecycle.deleted) {
      throw const WriterRefusal(SyncNotFoundFailure());
    }
    final descriptor = await this.descriptor(key);
    if (existingOnly ||
        (old != null && old.state.lifecycle == WalletLifecycle.active)) {
      revisions.begin(key, WriteIntent.load);
      late NativeWriteSession session;
      var rebuilt = false;
      try {
        session = await sessions.open(descriptor, create: false);
      } on NativeStoreMissing {
        if (old == null || old.state.initializedSchema == 0) {
          cancelUnchanged(key, old);
          rethrow;
        }
        diagnostics(
          WriterLogLevel.warning,
          'Wallet writer rebuilding missing store network=${key.network}',
        );
        revisions.requireRebuild(key);
        session = await sessions.open(descriptor, create: true);
        rebuilt = true;
      }
      try {
        if (old?.issued case final issued? when rebuilt) {
          await session.revealAndPersist(issued);
        }
        final persistedFreezeLocks = await syncFreezeLocks(key, session);
        final issued = highestIndex(
          old?.issued,
          await session.lastIssuedIndex(),
        );
        if (!rebuilt &&
            !persistedFreezeLocks &&
            old != null &&
            old.state.lifecycle == WalletLifecycle.active &&
            old.state.initializedSchema == writerSchemaVersion &&
            old.descriptorHash == descriptorDigest(descriptor) &&
            old.liquidCachePath == session.liquidCachePath &&
            old.issued == issued) {
          cancelUnchanged(key, old);
          return WriterUnchanged(old.state.stamp);
        }
        return WriterCommitted(
          finish(
            key,
            needsSync: rebuilt ? true : null,
            issued: issued,
            initializedDescriptor: descriptor,
            liquidCachePath: session.liquidCachePath,
          ),
        );
      } finally {
        session.close();
      }
    }
    revisions.begin(key, WriteIntent.create);
    final session = await sessions.open(descriptor, create: true);
    try {
      await syncFreezeLocks(key, session);
      return WriterCommitted(
        finish(
          key,
          issued: highestIndex(old?.issued, await session.lastIssuedIndex()),
          initializedDescriptor: descriptor,
          liquidCachePath: session.liquidCachePath,
        ),
      );
    } finally {
      session.close();
    }
  }

  /// Captures an immutable chain-scan request under writer admission, without
  /// recording a write intent. The caller fetches after this method returns,
  /// then applies the fetched update through [sync]. Preparation may open the
  /// native store, but only commit may persist wallet graph changes.
  Future<Result<T, SyncFailure>> prepareSync<T>(
    WalletKey key, {
    WalletLifecycleToken? expectedLifecycle,
    required bool reconcile,
    required Future<T> Function(
      PublicWalletDescriptor descriptor,
      RevisionRecord record,
    )
    prepare,
  }) => run(
    key,
    WriteIntent.sync,
    () async {
      final record = active(key, expectedLifecycle: expectedLifecycle);
      final descriptor = await this.descriptor(key);
      try {
        return await prepare(descriptor, record);
      } on Object catch (error) {
        // A conflict opening/replaying an existing cache requires durable
        // repair. Live apply conflicts are returned as non-mutating outcomes.
        if (isLiquidStatusConflict(error)) {
          // Unlike commit, preparation has no existing pending intent.
          // Record a repair intent, then mark the store as needing repair.
          revisions.begin(key, WriteIntent.repair);
          revisions.requireRepair(key);
        }
        rethrow;
      }
    },
    expectedLifecycle: expectedLifecycle,
    reconcile: reconcile,
    syncPreparation: true,
  );

  /// With [adopt], first adopts the existing native store as
  /// `create(existingOnly: true)` would, under the same lock acquisition.
  Future<Result<WriterOutcome, SyncFailure>> sync(
    WalletKey key, {
    WalletLifecycleToken? expectedLifecycle,
    required WriterSyncOperation operation,
    bool reconcile = true,
    bool adopt = false,
    Future<Result<void, SyncFailure>> Function()? preflight,
    void Function(WalletKey key)? onSyncSettled,
  }) async => switch (await _sync(
    key,
    expectedLifecycle: expectedLifecycle,
    operation: operation,
    reconcile: reconcile,
    adopt: adopt,
    preflight: preflight,
    onSyncSettled: onSyncSettled,
  )) {
    DetachedSyncCommitted(:final outcome) => Ok(outcome),
    DetachedSyncFailed(:final failure) => Err(failure),
    DetachedSyncRefetchAllowed(:final failure) => Err(failure),
  };

  /// The worker may refetch only after this verdict returns, outside the lease.
  Future<DetachedSyncVerdict> commitDetached(
    WalletKey key, {
    WalletLifecycleToken? expectedLifecycle,
    required WriterDetachedSyncOperation operation,
    required bool reconcile,
    WalletRevision? expectedRevision,
    Future<Result<void, SyncFailure>> Function()? preflight,
    void Function(WalletKey key)? onSyncSettled,
  }) => _sync(
    key,
    expectedLifecycle: expectedLifecycle,
    operation: operation,
    reconcile: reconcile,
    preflight: preflight,
    expectedRevision: expectedRevision,
    onSyncSettled: onSyncSettled,
    detached: true,
  );

  Future<DetachedSyncVerdict> _sync(
    WalletKey key, {
    WalletLifecycleToken? expectedLifecycle,
    required WriterSyncOperation operation,
    required bool reconcile,
    bool adopt = false,
    Future<Result<void, SyncFailure>> Function()? preflight,
    WalletRevision? expectedRevision,
    void Function(WalletKey key)? onSyncSettled,
    bool detached = false,
  }) async {
    // Keep the existing failure reporting in run. Only this admission can
    // attest that its busy refusal came from a stale basis or a closed intent.
    var refetchAllowed = false;
    final settledCallback = onSyncSettled ?? this.onSyncSettled;
    final result = await run(
      key,
      WriteIntent.sync,
      () async {
        if (adopt) {
          await _create(key, existingOnly: true);
        }
        final record = active(key, expectedLifecycle: expectedLifecycle);
        final descriptor = await this.descriptor(key);
        if (preflight != null) value(await preflight());
        if (expectedRevision != null &&
            record.state.stamp != expectedRevision) {
          refetchAllowed = true;
          throw const WriterRefusal(SyncBusyFailure());
        }
        final nowEpochSeconds =
            clock.now().millisecondsSinceEpoch ~/
            Duration.millisecondsPerSecond;
        final cutoffEpochSeconds = nowEpochSeconds - 300;
        if (key.network is BitcoinNetwork) {
          if (operation case final WriterSyncLocalBroadcasts observer) {
            observer.setProtectedLocalBroadcasts(
              revisions.protectedLocalBroadcasts(
                key,
                cutoffEpochSeconds: cutoffEpochSeconds,
              ),
            );
          }
        }
        await revisions.beginSync(key);
        late Result<void, SyncFailure> result;
        try {
          result = await operation.execute(
            descriptor,
            issuedReceiveIndex: record.issued,
          );
        } on Object catch (error) {
          if (isLiquidStatusConflict(error)) revisions.requireRepair(key);
          rethrow;
        }
        if (result case Err(failure: SyncNeedsRepairFailure())) {
          revisions.requireRepair(key);
        } else if (result case Err(:final failure)) {
          final stale =
              detached &&
              failure is SyncBusyFailure &&
              operation is WriterDetachedSyncOperation &&
              operation.rejectedFetchedUpdate;
          if (operation case WriterSyncMutation(mayHaveMutated: false)) {
            // The cancellation flag suppresses a *new* failure bit. It does not
            // clear or upgrade the previous state, nor publish a sync receipt.
            cancelUnchanged(key, record, syncSucceeded: stale);
          } else {
            // Native work completed with an uncertain mutation: invalidate readers,
            // but never claim a successful sync or clear a prior repair barrier.
            final stamp = finish(key, syncFailed: true);
            final numbers = internalWalletRevisionNumbers(stamp);
            diagnostics(
              WriterLogLevel.fine,
              'Writer revision invalidated generation=${numbers.generation} revision=${numbers.revision} reason=${failure.logCode}',
            );
          }
          refetchAllowed = stale;
        }
        value(result);
        final coversFullWallet = switch (operation) {
          final WriterSyncLocalBroadcasts observer => observer.coversFullWallet,
          _ => true,
        };
        var keepNeedsSync = false;
        if (key.network is BitcoinNetwork && coversFullWallet) {
          if (operation case final WriterSyncLocalBroadcasts observer) {
            if (observer.observedListedTxids case final listedTxids?) {
              final conflictTxids = observer.observedConflictTxids;
              revisions.pruneLocalBroadcasts(
                key,
                observedTxids: listedTxids,
                conflictTxids: conflictTxids,
                cutoffEpochSeconds: cutoffEpochSeconds,
              );
              keepNeedsSync = revisions.hasUnsettledUnpersistedBroadcasts(
                key,
                observedTxids: listedTxids,
                conflictTxids: conflictTxids,
                cutoffEpochSeconds: cutoffEpochSeconds,
              );
            }
          }
        }
        if (operation case WriterSyncChanges(:final hasChanges)
            when !keepNeedsSync &&
                !hasChanges &&
                !record.needsSync &&
                !record.state.syncFailed) {
          cancelUnchanged(key, record, syncSucceeded: true);
          if (coversFullWallet) settledCallback?.call(key);
          return WriterUnchanged(record.state.stamp);
        }
        final committed = finish(
          key,
          needsSync: coversFullWallet ? keepNeedsSync : null,
        );
        if (coversFullWallet && !keepNeedsSync) {
          settledCallback?.call(key);
        }
        return WriterCommitted(committed);
      },
      expectedLifecycle: expectedLifecycle,
      reconcile: reconcile,
    );
    return switch (result) {
      Ok(:final value) => DetachedSyncCommitted(value),
      Err(failure: final SyncBusyFailure failure) when refetchAllowed =>
        DetachedSyncRefetchAllowed(failure),
      Err(:final failure) => DetachedSyncFailed(failure),
    };
  }

  /// Runs [operation] under one writer lock acquisition, after resuming any
  /// interrupted intent. Throw [WriterRefusal] to return a typed failure.
  Future<Result<T, SyncFailure>> run<T>(
    WalletKey key,
    WriteIntent intent,
    Future<T> Function() operation, {
    WalletLifecycleToken? expectedLifecycle,
    bool allowRepairIntent = false,
    bool deleting = false,
    bool preparing = false,
    bool reconcile = true,
    bool spend = false,
    bool syncPreparation = false,
  }) async {
    if (expectedLifecycle != null && expectedLifecycle.key != key) {
      const failure = SyncNotFoundFailure();
      _reportFailure(key, failure);
      return const Err(failure);
    }
    final failure = nativeKeyFailure(key);
    if (failure != null) {
      _reportFailure(key, failure);
      return Err(failure);
    }
    final trace = LeaseDiagnostics(
      role: LeaseRole.writer,
      intent: preparing
          ? LeaseIntent.prepareReimport
          : spend
          ? LeaseIntent.spend
          : switch (intent) {
              WriteIntent.create => LeaseIntent.create,
              WriteIntent.receive => LeaseIntent.receive,
              WriteIntent.delete => LeaseIntent.delete,
              WriteIntent.repair || WriteIntent.rebuild => LeaseIntent.repair,
              WriteIntent.load => LeaseIntent.reconcile,
              WriteIntent.broadcast => LeaseIntent.spend,
              WriteIntent.sync => LeaseIntent.sync,
            },
      scope: leaseScope,
      sink: diagnostics,
    );
    final acquisition = await WriterLock.acquireWriter(
      documentsDirectory,
      key,
      diagnostics: trace,
    );
    if (acquisition case Err(:final failure)) {
      _reportFailure(key, failure);
      return Err(failure);
    }
    final lock = (acquisition as Ok<WriterLock, SyncFailure>).value;
    final watch = Stopwatch()..start();
    try {
      final admitted = revisions.record(key);
      if (expectedLifecycle != null) {
        expectLifecycle(admitted, expectedLifecycle);
      }
      if (!reconcile &&
          (admitted == null ||
              admitted.intent != null ||
              admitted.state.lifecycle != WalletLifecycle.active ||
              admitted.state.initializedSchema != writerSchemaVersion ||
              admitted.needsSync)) {
        trace.busy(
          admitted != null &&
                  admitted.state.initializedSchema != writerSchemaVersion
              ? LeaseBusySource.schemaGate
              : LeaseBusySource.lifecycleGate,
        );
        throw const WriterRefusal(SyncBusyFailure());
      }
      // Delete must remain possible for damaged stores: it supersedes an
      // unfinished write, but completes an existing tombstone without another
      // generation increment.
      if (reconcile &&
          (!deleting || revisions.record(key)?.intent == WriteIntent.delete)) {
        await _reconcile(key, allowRepairIntent: allowRepairIntent);
      }
      final value = await trace.run(operation);
      final stamp = revisions.record(key)?.state.stamp;
      final stampNumbers = stamp == null
          ? null
          : internalWalletRevisionNumbers(stamp);
      final unchanged =
          value is WriterUnchanged ||
          (value is ReceiveAddressIssued &&
              value.revision == admitted?.state.stamp);
      _failures.remove(key);
      diagnostics(
        WriterLogLevel.fine,
        'Wallet writer finished intent=${intent.name} outcome=${preparing || syncPreparation
            ? 'prepared'
            : unchanged
            ? 'unchanged'
            : 'committed'} network=${key.network} generation=${stampNumbers?.generation} revision=${stampNumbers?.revision} duration_ms=${watch.elapsedMilliseconds}',
      );
      return Ok(value);
    } on Exception catch (error) {
      if (error is SqliteException && error.resultCode == 5) {
        trace.busy(LeaseBusySource.revisionRead);
      }
      final mapped = mapFailure(error);
      final failure = mapped is SyncNeedsRepairFailure
          ? SyncNeedsRepairFailure(revisions.record(key)?.state.stamp)
          : mapped;
      _reportFailure(key, failure);
      return Err(failure);
    } finally {
      lock.release();
      revisions.onWriteReleased?.call(key);
    }
  }

  Future<void> _reconcile(
    WalletKey key, {
    bool allowRepairIntent = false,
  }) async {
    final record = revisions.record(key);
    if (record == null || record.intent == null) return;
    final recordNumbers = internalWalletRevisionNumbers(record.state.stamp);
    diagnostics(
      WriterLogLevel.warning,
      'Wallet writer reconciling interrupted intent=${record.intent?.name} network=${key.network} generation=${recordNumbers.generation} revision=${recordNumbers.revision}',
    );
    if (record.intent == WriteIntent.delete) {
      await sessions.delete(key);
      finish(key);
      return;
    }
    final descriptor = await this.descriptor(key);
    if (record.intent == WriteIntent.rebuild) {
      await _resumeRebuild(descriptor, record.issued);
      return;
    }
    if (record.intent == WriteIntent.repair) {
      if (!allowRepairIntent) {
        throw const WriterRefusal(SyncNeedsRepairFailure());
      }
      final cachePath = await rebuild(descriptor, record.issued);
      finish(
        key,
        needsSync: true,
        initializedDescriptor: descriptor,
        liquidCachePath: cachePath,
      );
      return;
    }
    late NativeWriteSession session;
    try {
      session = await sessions.open(
        descriptor,
        create: record.intent == WriteIntent.create,
      );
    } on NativeStoreMissing {
      if (record.state.initializedSchema == 0 &&
          (record.intent == WriteIntent.load ||
              record.intent == WriteIntent.broadcast)) {
        cancelUnchanged(key, null);
        return;
      }
      if (record.intent != WriteIntent.load &&
          record.intent != WriteIntent.broadcast &&
          !_canRebuildInterruptedLiquidCache(descriptor, record)) {
        rethrow;
      }
      diagnostics(
        WriterLogLevel.warning,
        'Wallet writer rebuilding interrupted missing store network=${key.network}',
      );
      final reserved = record.intent == WriteIntent.receive
          ? highestIndex(record.issued, record.candidate)
          : null;
      revisions.requireRebuild(key, issued: reserved);
      await _resumeRebuild(descriptor, reserved ?? record.issued);
      return;
    } on Object catch (error) {
      if (!allowRepairIntent || !isLiquidStatusConflict(error)) rethrow;
      revisions.requireRepair(key);
      final cachePath = await rebuild(descriptor, record.issued);
      finish(
        key,
        needsSync: true,
        initializedDescriptor: descriptor,
        liquidCachePath: cachePath,
      );
      return;
    }
    try {
      final candidate = record.candidate;
      if (record.intent == WriteIntent.receive && candidate != null) {
        await session.revealAndPersist(candidate);
      }
      // Unknown sync completion still invalidates snapshots. It does not
      // unblock post-repair receive or produce any payment-seen receipt.
      finish(
        key,
        needsSync: record.intent == WriteIntent.broadcast ? true : null,
        issued: highestIndex(
          highestIndex(record.issued, candidate),
          await session.lastIssuedIndex(),
        ),
        initializedDescriptor: descriptor,
        liquidCachePath: session.liquidCachePath,
      );
    } finally {
      session.close();
    }
  }

  /// Reopening no longer creates a missing Liquid cache. Recover a proven
  /// interrupted wallet without treating an absent store root as a cache loss.
  bool _canRebuildInterruptedLiquidCache(
    PublicWalletDescriptor descriptor,
    RevisionRecord record,
  ) {
    final cache = record.liquidCachePath;
    if (descriptor is! LiquidWalletDescriptor ||
        record.state.initializedSchema != writerSchemaVersion ||
        record.descriptorHash == null ||
        cache == null ||
        (record.intent != WriteIntent.receive &&
            record.intent != WriteIntent.sync)) {
      return false;
    }
    final root = nativeWalletStoragePath(documentsDirectory, descriptor.key);
    return FileSystemEntity.typeSync(root, followLinks: false) ==
            FileSystemEntityType.directory &&
        FileSystemEntity.typeSync('$root/$cache', followLinks: false) ==
            FileSystemEntityType.notFound;
  }

  Future<void> _resumeRebuild(
    PublicWalletDescriptor descriptor,
    int? issued,
  ) async {
    late NativeWriteSession session;
    try {
      session = await sessions.open(descriptor, create: false);
    } on NativeStoreMissing {
      session = await sessions.open(descriptor, create: true);
    }
    try {
      if (issued != null) await session.revealAndPersist(issued);
      await syncFreezeLocks(descriptor.key, session);
      finish(
        descriptor.key,
        needsSync: true,
        initializedDescriptor: descriptor,
        liquidCachePath: session.liquidCachePath,
      );
    } finally {
      session.close();
    }
  }

  /// Makes the native user-freeze locks of a Bitcoin [session] match the
  /// freezes, under the wallet's lease. Opening a wallet never fails on it: a
  /// spend runs the same reconcile first and refuses when it cannot.
  Future<bool> syncFreezeLocks(
    WalletKey key,
    NativeWriteSession session,
  ) async {
    final freezes = _freezes;
    final locks = session.freezeLocks;
    if (freezes == null || locks == null) return false;
    final synced = await freezes.syncNativeFreezeLocks(locks, walletId: key.id);
    if (synced case Err(:final failure)) {
      diagnostics(
        WriterLogLevel.warning,
        'Wallet writer freeze locks not synchronized network=${key.network} category=${failure.logCode}',
      );
      return false;
    }
    return locks.persist();
  }

  /// Erases and recreates the store, replaying [issued]. Call under [run].
  Future<String?> rebuild(
    PublicWalletDescriptor descriptor,
    int? issued,
  ) async {
    diagnostics(
      WriterLogLevel.warning,
      'Wallet writer repair started network=${descriptor.key.network}',
    );
    await sessions.delete(descriptor.key);
    final session = await sessions.open(descriptor, create: true);
    try {
      if (issued != null) await session.revealAndPersist(issued);
      return session.liquidCachePath;
    } finally {
      session.close();
    }
  }

  /// Commits the pending intent, then publishes the new state in this isolate.
  WalletRevision finish(
    WalletKey key, {
    int? issued,
    bool? needsSync,
    bool? syncFailed,
    PublicWalletDescriptor? initializedDescriptor,
    String? liquidCachePath,
  }) {
    final state = revisions.finish(
      key,
      issued: issued,
      needsSync: needsSync,
      syncFailed: syncFailed,
      initializedDescriptor: initializedDescriptor,
      liquidCachePath: liquidCachePath,
    );
    reader.publish(state);
    return state.stamp;
  }

  /// Clears a proven non-mutating intent and publishes the restored state.
  void cancelUnchanged(
    WalletKey key,
    RevisionRecord? previous, {
    bool syncSucceeded = false,
  }) {
    final state = revisions.cancelUnchanged(
      key,
      previous,
      syncSucceeded: syncSucceeded,
    );
    if (state != null) reader.publish(state);
  }

  /// Atomically removes an unpersisted local broadcast for [txid], clears the
  /// broadcast intent back to [previous], and publishes the restored state.
  void cancelBroadcast(WalletKey key, RevisionRecord? previous, String txid) {
    final state = revisions.cancelBroadcast(key, previous, txid);
    if (state != null) reader.publish(state);
  }

  int? highestIndex(int? left, int? right) => left == null
      ? right
      : right == null
      ? left
      : math.max(left, right);

  /// Resolves the descriptor and refuses one whose hash differs from the one
  /// the store was initialized with.
  Future<PublicWalletDescriptor> descriptor(WalletKey key) async {
    final descriptor = value(await _resolve(key));
    if (descriptor.key != key) {
      throw const WriterRefusal(SyncInvalidCatalogFailure());
    }
    final failure = nativeDescriptorFailure(descriptor);
    if (failure != null) throw WriterRefusal(failure);
    final record = revisions.record(key);
    final previousHash = record?.descriptorHash;
    if (record?.state.lifecycle != WalletLifecycle.deleted &&
        previousHash != null &&
        previousHash != descriptorDigest(descriptor)) {
      throw const WriterRefusal(SyncInvalidCatalogFailure());
    }
    return descriptor;
  }

  RevisionRecord active(
    WalletKey key, {
    WalletLifecycleToken? expectedLifecycle,
  }) {
    final record = revisions.record(key);
    if (expectedLifecycle != null) {
      expectLifecycle(record, expectedLifecycle);
    }
    if (record == null || record.state.lifecycle != WalletLifecycle.active) {
      throw const WriterRefusal(SyncNotFoundFailure());
    }
    return record;
  }

  void expectLifecycle(RevisionRecord? record, WalletLifecycleToken expected) {
    if (record == null ||
        record.state.lifecycle == WalletLifecycle.deleted ||
        internalWalletRevisionLifecycle(record.state.stamp) != expected) {
      throw const WriterRefusal(SyncNotFoundFailure());
    }
  }

  void _reportFailure(WalletKey key, SyncFailure failure) {
    if (!reportFailures || _failures[key] == failure.runtimeType) return;
    _failures[key] = failure.runtimeType;
    if (failure is SyncStorageFailure) {
      diagnostics(
        WriterLogLevel.severe,
        'Wallet writer unexpected storage failure category=${failure.logCode}',
      );
    } else {
      diagnostics(
        WriterLogLevel.warning,
        'Wallet writer operation unavailable network=${key.network} category=${failure.logCode}',
      );
    }
  }

  static T value<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw WriterRefusal(failure),
  };

  /// Shares this session's bounded failure reporting while spend/funding
  /// operations manage their own writer lock outside [run].
  void reportSpendFailure(WalletKey key, SyncFailure failure) =>
      _reportFailure(key, failure);

  /// Ends a funding failure episode on success, as [run] does for other commands.
  void reportSpendSuccess(WalletKey key) => _failures.remove(key);

  /// Only an [Exception] becomes a typed failure. Callers let anything else
  /// thrown, a programmer [Error] above all, propagate with its trace.
  static SyncFailure mapFailure(Exception error) {
    if (error is WriterRefusal) return error.failure;
    if (error is NativeStoreMissing) {
      return const SyncNotFoundFailure();
    }
    if (error is NativeNetworkUnsupported) {
      return const SyncUnsupportedNetworkFailure();
    }
    if (error is SqliteException && error.resultCode == 5) {
      return const SyncBusyFailure();
    }
    if (isLiquidStatusConflict(error)) {
      return const SyncNeedsRepairFailure();
    }
    return const SyncStorageFailure();
  }
}

/// Thrown inside [WriterSession.run] to end the operation with [failure].
final class WriterRefusal implements Exception {
  final SyncFailure failure;
  const WriterRefusal(this.failure);
}

sealed class DetachedSyncVerdict {
  const DetachedSyncVerdict();
}

final class DetachedSyncCommitted extends DetachedSyncVerdict {
  final WriterOutcome outcome;
  const DetachedSyncCommitted(this.outcome);
}

final class DetachedSyncRefetchAllowed extends DetachedSyncVerdict {
  final SyncBusyFailure failure;
  const DetachedSyncRefetchAllowed(this.failure);
}

final class DetachedSyncFailed extends DetachedSyncVerdict {
  final SyncFailure failure;
  const DetachedSyncFailed(this.failure);
}
