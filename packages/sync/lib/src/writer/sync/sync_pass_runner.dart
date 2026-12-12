import 'dart:io';
import 'dart:isolate';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:rust_bindings/lwk.dart' as lwk;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;

import '../../domain/native_network_policy.dart';
import '../../domain/ports/wallet_revision_reader_port.dart';
import '../../domain/public_wallet_descriptor.dart';
import '../../domain/sync_completion.dart';
import '../../domain/sync_failure.dart';
import '../../domain/wallet_revision.dart';
import '../../revision/revision_store_datasource.dart';
import '../../revision/sqlite_wallet_revision_reader.dart';
import '../datasources/bdk_electrum_datasource.dart';
import '../datasources/native_store_errors.dart';
import '../lease_diagnostics.dart';
import '../native_store_paths.dart';
import '../native_write_session.dart';
import '../writer_session.dart';
import '../writer_sync_operation.dart';
import 'bitcoin_sync_pass.dart';
import 'liquid_sync_pass.dart';
import 'prepared_bitcoin_sync.dart';
import 'prepared_sync_pass.dart';
import 'sync_pass.dart';

/// Top-level worker entry point executed inside `compute` by `ElectrumSync`.
Future<SyncPassOutcome> performSyncPass(SyncParams params) async {
  final key = params.descriptor.key;
  final failure = nativeDescriptorFailure(params.descriptor);
  if (failure != null) {
    return SyncPassOutcome(
      Err<SyncCompletion, SyncFailure>(failure),
      retryable: false,
    );
  }
  // Fail fast before SDK initialization or network access. The writer rechecks
  // existence under its lease; this preliminary check never authorizes creation.
  final path = nativeWalletStoragePath(params.root, key);
  final exists = params.descriptor is LiquidWalletDescriptor
      ? Directory(path).existsSync()
      : File(path).existsSync();
  if (!exists) {
    return SyncPassOutcome(
      const Err<SyncCompletion, SyncFailure>(SyncNotFoundFailure()),
      retryable: false,
    );
  }
  BdkElectrumDatasource? probe;
  try {
    // ⚠️ Liquid probes directly, like the LWK sync that follows: no Tor.
    probe = BdkElectrumDatasource.connect(
      params.connection,
      direct: params.descriptor is LiquidWalletDescriptor,
    );
    probe.ping();
  } on Exception {
    return SyncPassOutcome(
      const Err<SyncCompletion, SyncFailure>(SyncConnectionFailure()),
      retryable: true,
    );
  } finally {
    probe?.dispose();
  }
  if (params.descriptor is LiquidWalletDescriptor) await BullSdk.init();
  final RevisionStoreDatasource revisions;
  try {
    // The foreground created the store before any pass; the worker only opens it.
    revisions = RevisionStoreDatasource.openExisting(
      revisionStorePath(params.root),
    );
  } on RevisionStoreUnavailable {
    return SyncPassOutcome.failed(SyncStorageFailure());
  }
  final reader = SqliteWalletRevisionReader(revisions);
  var settled = false;
  final writer = WriterSession.worker(
    documentsDirectory: params.root,
    revisions: revisions,
    reader: reader,
    sessions: SdkWriteSessions(params.root),
    descriptor: params.descriptor,
    leaseScope: params.headless ? LeaseScope.headless : LeaseScope.compute,
    onSyncSettled: (_) => settled = true,
    diagnostics: (level, message) => params.diagnostics.send((
      level,
      message.startsWith('event=lease_')
          ? message
          : '$message run=${params.runId} headless=${params.headless}',
    )),
  );
  try {
    final outcome = await _dispatchSyncPass(params, reader, writer);
    return outcome.withSettled(settled);
  } finally {
    await reader.close();
    revisions.close();
    // Same-port ordering plus acknowledgement drains all diagnostics before
    // compute returns and the foreground closes its listener.
    final acknowledged = ReceivePort();
    params.diagnostics.send(acknowledged.sendPort);
    await acknowledged.first;
    acknowledged.close();
  }
}

@visibleForTesting
Future<SyncPassOutcome> dispatchSyncPassForTesting(
  SyncParams params,
  WalletRevisionReaderPort reader,
  WriterSession writer,
) => _dispatchSyncPass(params, reader, writer);

Future<SyncPassOutcome> _dispatchSyncPass(
  SyncParams params,
  WalletRevisionReaderPort reader,
  WriterSession writer,
) async {
  final current = await reader.read(params.descriptor.key);
  final bool adopt;
  switch (current) {
    case Ok(value: final state) when state.lifecycle == WalletLifecycle.deleted:
      return SyncPassOutcome(
        const Err<SyncCompletion, SyncFailure>(SyncNotFoundFailure()),
        retryable: false,
      );
    case Ok(value: final state):
      adopt = state.initializedSchema != writerSchemaVersion;
    case Err(failure: SyncNotFoundFailure()):
      adopt = true;
    case Err(:final failure):
      if (failure is SyncBusyFailure) {
        LeaseDiagnostics(
          role: LeaseRole.writer,
          intent: LeaseIntent.sync,
          scope: params.headless ? LeaseScope.headless : LeaseScope.compute,
          sink: (level, message) => params.diagnostics.send((level, message)),
        ).busy(LeaseBusySource.revisionRead);
      }
      return SyncPassOutcome(
        Err<SyncCompletion, SyncFailure>(failure),
        retryable: false,
      );
  }
  if (adopt) {
    if (params.headless) {
      LeaseDiagnostics(
        role: LeaseRole.writer,
        intent: LeaseIntent.sync,
        scope: LeaseScope.headless,
        sink: (level, message) => params.diagnostics.send((level, message)),
      ).busy(LeaseBusySource.schemaGate);
      return SyncPassOutcome(
        const Err<SyncCompletion, SyncFailure>(SyncBusyFailure()),
        retryable: false,
      );
    }
  }
  if (!adopt) {
    return await _performDetachedSync(params, writer);
  }
  final operation = _NativeSyncOperation(params);
  // The foreground adopts, then syncs, under one writer lock acquisition.
  final result = await writer.sync(
    params.descriptor.key,
    expectedLifecycle: params.lifecycle,
    operation: operation,
    reconcile: !params.headless,
    adopt: adopt,
    preflight: params.allowInitialScan ? null : () => checkInitialScan(params),
  );
  return switch (result) {
    Err(:final failure) => SyncPassOutcome(
      Err<SyncCompletion, SyncFailure>(failure),
      retryable: false,
    ),
    Ok(:final value) => SyncPassOutcome(
      operation.result?.map(
            (completion) => completion.committed(value.revision),
          ) ??
          const Err<SyncCompletion, SyncFailure>(SyncStorageFailure()),
      retryable: false,
      cacheDiagnostics: operation.cacheDiagnostics,
    ),
  };
}

Future<SyncPassOutcome> _performDetachedSync(
  SyncParams params,
  WriterSession writer,
) async {
  final key = params.descriptor.key;
  final isBitcoin = params.descriptor is BitcoinWalletDescriptor;
  for (var attempt = 0; attempt < 2; attempt++) {
    final operation = _NativeSyncOperation(params);
    PreparedSyncPass? prepared;
    WalletRevision? preparedStamp;
    var nativePreparationFailed = false;
    try {
      final admission = await writer.prepareSync<PreparedSyncPass>(
        key,
        expectedLifecycle: params.lifecycle,
        reconcile: !params.headless,
        prepare: (descriptor, record) async {
          preparedStamp = record.state.stamp;
          final PreparedSyncPass pass;
          try {
            pass = switch (descriptor) {
              final BitcoinWalletDescriptor bitcoin => prepareBitcoinSync(
                params,
                bitcoin,
              ),
              final LiquidWalletDescriptor liquid => await prepareLiquidSync(
                params,
                liquid,
                record.issued,
              ),
            };
          } on Exception catch (error) {
            // Record provenance before WriterSession maps the exception.
            // Refusals and Liquid replay/repair never use the generic
            // failed-sync admission below.
            nativePreparationFailed = _isNativePreparationFailure(
              descriptor,
              error,
            );
            rethrow;
          }
          // Own the pass before the writer's post-operation bookkeeping.
          prepared = pass;
          return pass;
        },
      );
      switch (admission) {
        case Err(:final failure):
          // The writer's mapped result must still be a store failure before
          // we enter failed-sync admission.
          if (!nativePreparationFailed ||
              (failure is! SyncStorageFailure &&
                  failure is! SyncNotFoundFailure)) {
            return SyncPassOutcome.failed(failure);
          }
          operation.failureBeforeApply = failure;
        case Ok(:final value):
          operation.prepared = value;
          if (await value.fetch() case Err(:final failure)) {
            operation.failureBeforeApply = failure;
          }
      }
      final stamp = preparedStamp;
      final expectedLifecycle = stamp != null
          ? internalWalletRevisionLifecycle(stamp)
          : params.lifecycle;
      final verdict = await writer.commitDetached(
        key,
        expectedLifecycle: expectedLifecycle,
        operation: operation,
        reconcile: !params.headless,
        expectedRevision: isBitcoin ? preparedStamp : null,
        // Successful Liquid applies check their own cache basis; failed Liquid
        // passes check the prepared stamp.
        preflight: isBitcoin || operation.failureBeforeApply == null
            ? null
            : () async =>
                  writer
                          .active(key, expectedLifecycle: expectedLifecycle)
                          .state
                          .stamp ==
                      preparedStamp
                  ? const Ok(null)
                  : const Err(SyncBusyFailure()),
      );
      switch (verdict) {
        case DetachedSyncCommitted(:final outcome):
          await prepared?.finishCache();
          return SyncPassOutcome(
            operation.result?.map(
                  (completion) => completion.committed(outcome.revision),
                ) ??
                const Err(SyncStorageFailure()),
            retryable: false,
            cacheDiagnostics: prepared?.cacheDiagnostics,
          );
        case DetachedSyncRefetchAllowed(:final failure):
          // A stale basis did not prevent an apply if fetch already failed.
          if (operation.failureBeforeApply case final fetchFailure?) {
            return SyncPassOutcome.failed(fetchFailure);
          }
          if (attempt == 0) continue;
          return SyncPassOutcome.failed(failure);
        case DetachedSyncFailed(:final failure):
          return SyncPassOutcome.failed(failure);
      }
    } finally {
      operation.prepared = null;
      prepared?.close();
    }
  }
  return SyncPassOutcome.failed(const SyncBusyFailure());
}

bool _isNativePreparationFailure(
  PublicWalletDescriptor descriptor,
  Exception error,
) =>
    error is bdk.PersistenceException ||
    error is bdk.LoadWithPersistException ||
    (descriptor is LiquidWalletDescriptor && error is NativeStoreMissing) ||
    (error is lwk.LwkError && !isLiquidStatusConflict(error));

final class _NativeSyncOperation
    implements
        WriterDetachedSyncOperation,
        WriterSyncMutation,
        WriterSyncChanges,
        WriterSyncLocalBroadcasts {
  Set<String> _protectedLocalBroadcasts = const {};
  Set<String>? _observedListedTxids;
  Set<String> _observedConflictTxids = const {};

  @override
  bool get coversFullWallet =>
      prepared?.coversFullWallet ?? params.targets.isEmpty;

  @override
  void setProtectedLocalBroadcasts(Set<String> txids) {
    _protectedLocalBroadcasts = txids;
  }

  @override
  Set<String>? get observedListedTxids => _observedListedTxids;

  @override
  Set<String> get observedConflictTxids => _observedConflictTxids;

  @override
  bool mayHaveMutated = false;
  @override
  bool hasChanges = true;
  final SyncParams params;
  PreparedSyncPass? prepared;
  SyncFailure? failureBeforeApply;
  Result<SyncCompletion, SyncFailure>? result;
  String? cacheDiagnostics;
  _NativeSyncOperation(this.params);

  @override
  bool get rejectedFetchedUpdate =>
      result is Err<SyncCompletion, SyncFailure> &&
      (prepared?.needsRefetch ?? false);

  @override
  Future<Result<void, SyncFailure>> execute(
    PublicWalletDescriptor descriptor, {
    required int? issuedReceiveIndex,
  }) async {
    // A failed native preparation or fetch still goes through the writer
    // gates, but must not enter native apply or retry the failed operation.
    if (failureBeforeApply case final failure?) return Err(failure);
    final detached = prepared;
    if (detached != null) {
      final outcome = await detached.commit(
        descriptor,
        issuedReceiveIndex,
        markMutation: () => mayHaveMutated = true,
        reportChanges: (changed) => hasChanges = changed,
        protectedLocalBroadcasts: _protectedLocalBroadcasts,
        reportListedTxids: (listed) => _observedListedTxids = listed,
        reportConflictTxids: (conflicts) => _observedConflictTxids = conflicts,
      );
      result = outcome.result;
      cacheDiagnostics = outcome.cacheDiagnostics;
      return switch (outcome.result) {
        Ok() => const Ok(null),
        Err(:final failure) => Err(failure),
      };
    }
    final attempt = switch (descriptor) {
      LiquidWalletDescriptor() => await liquidSyncPass(
        params,
        descriptor,
        issuedReceiveIndex,
        markMutation: () => mayHaveMutated = true,
      ),
      BitcoinWalletDescriptor() => await bitcoinSyncPass(
        params,
        descriptor,
        markMutation: () => mayHaveMutated = true,
        reportChanges: (changed) => hasChanges = changed,
      ),
    };
    result = attempt.result;
    cacheDiagnostics = attempt.cacheDiagnostics;
    return switch (attempt.result) {
      Ok() => const Ok(null),
      Err(:final failure) => Err(failure),
    };
  }
}
