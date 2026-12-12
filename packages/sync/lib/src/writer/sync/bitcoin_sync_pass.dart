import 'dart:io';

import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;

import '../../domain/public_wallet_descriptor.dart';
import '../../domain/sync_completion.dart';
import '../../domain/sync_failure.dart';
import '../datasources/bdk_electrum_datasource.dart';
import '../datasources/bdk_wallet_store_datasource.dart';
import '../datasources/electrum_cache_datasource.dart';
import '../datasources/native_store_errors.dart';
import '../native_store_paths.dart';
import 'bitcoin_cache_prefill.dart';
import 'bitcoin_spend_settlement.dart';
import 'payment_observation.dart';
import 'sync_pass.dart';

/// The synchronous Bitcoin pass for foreground adoption. Admitted wallets
/// use `prepareBitcoinSync` instead.
Future<SyncPassOutcome> bitcoinSyncPass(
  SyncParams params,
  BitcoinWalletDescriptor descriptor, {
  required void Function() markMutation,
  required void Function(bool) reportChanges,
}) async {
  final watch = Stopwatch()..start();
  final connection = params.connection;
  final targets = params.targets;
  final targeted = targets.isNotEmpty;
  final path = nativeWalletStoragePath(params.root, descriptor.key);
  if (BdkWalletStoreDatasource.network(descriptor.key.network) == null) {
    return SyncPassOutcome.failed(const SyncUnsupportedNetworkFailure());
  }
  if (!File(path).existsSync()) {
    return SyncPassOutcome.failed(SyncNotFoundFailure());
  }
  BdkElectrumDatasource? electrum;
  BdkWalletStoreDatasource? store;
  ElectrumCacheDatasource? cache;
  var retryable = true;
  SyncFailure failure = const SyncConnectionFailure();
  try {
    electrum = BdkElectrumDatasource.connect(connection);
    // Even opening a persister can initialize tables. Fallback is deliberately
    // limited to connection establishment, before any native store is opened.
    retryable = false;
    failure = const SyncStorageFailure();
    try {
      store = BdkWalletStoreDatasource.load(path, descriptor);
    } on NativeNetworkUnsupported {
      return SyncPassOutcome.failed(const SyncInvalidCatalogFailure());
    }
    final wallet = store.wallet;
    final height = checkpointHeight(wallet);
    final mode = syncModeFor(params, height);
    cache = ElectrumCacheDatasource.open(path);
    final prefill = cache == null
        ? null
        : prefillFromCache(cache, electrum, wallet);
    final batchSize = (connection.stopGap ~/ 4).clamp(50, 1000);
    // Keep the existing adoption sequence: revealed-script observations,
    // then discovery past the revealed range when requested.
    if (targeted) {
      // A targeted pass covers the wallet's own indices only, and judges its
      // targets from the canonical transactions it applies, never from the id
      // it was given. Coverage is per target: a proposal a receiver must judge
      // carries counterparty outputs and sender inputs this wallet owns no
      // script of, so one owned component is enough to cover the target.
      final coverage = coveredIndices(wallet, targets);
      if (coverage.targets.isEmpty) {
        // No target touches a script or outpoint this wallet owns: nothing was
        // covered, so nothing may be reported absent.
        reportChanges(false);
        return SyncPassOutcome(
          Ok(SyncCompletion(mode, watch.elapsed)),
          retryable: false,
          cacheDiagnostics: ElectrumCacheDatasource.describe(
            opened: cache != null,
            rebuilt: cache?.rebuilt ?? false,
            prefill: prefill,
            parents: null,
          ),
        );
      }
      failure = const SyncConnectionFailure();
      final bdk.Update update;
      try {
        update = electrum.syncScriptIndices(
          wallet,
          externalIndices: coverage.indices.external,
          internalIndices: coverage.indices.internal,
          batchSize: batchSize,
        );
      } on bdk.SpkIndexException {
        failure = const SyncStorageFailure();
        rethrow;
      }
      failure = const SyncStorageFailure();
      final bdk.UpdateTransactionObservations observations;
      try {
        observations = update.transactionObservations();
        markMutation();
        wallet.applyUpdate(update: update);
      } finally {
        update.dispose();
      }
      final presence = observeQueriedTargets(
        wallet,
        coverage.targets,
        observations,
      );
      reportChanges(store.persist());
      return SyncPassOutcome(
        Ok(
          SyncCompletion(
            mode,
            watch.elapsed,
            visibleTransactionIds: presence.visible,
            coveredTransactionIds: presence.conclusive,
          ),
        ),
        retryable: false,
        cacheDiagnostics: ElectrumCacheDatasource.describe(
          opened: cache != null,
          rebuilt: cache?.rebuilt ?? false,
          prefill: prefill,
          parents: null,
        ),
      );
    }
    failure = const SyncConnectionFailure();
    final revealed = electrum.syncRevealedScripts(wallet, batchSize: batchSize);
    failure = const SyncStorageFailure();
    try {
      markMutation();
      wallet.applyUpdate(update: revealed);
    } finally {
      revealed.dispose();
    }
    if (mode != SyncMode.revealedScripts) {
      failure = const SyncConnectionFailure();
      final scanned = electrum.fullScan(
        wallet,
        stopGap: connection.stopGap,
        batchSize: batchSize,
      );
      failure = const SyncStorageFailure();
      try {
        wallet.applyUpdate(update: scanned);
      } finally {
        scanned.dispose();
      }
    }
    reportChanges(store.persist());
    final parents = cache == null
        ? null
        : rememberParents(cache, electrum, wallet);
    final incoming = params.collectIncoming
        ? await collectPaymentObservation(
            () => bitcoinIncoming(wallet),
            warning: params.observationWarning,
          )
        : null;
    return SyncPassOutcome(
      Ok(SyncCompletion(mode, watch.elapsed, incomingTxids: incoming)),
      retryable: false,
      cacheDiagnostics: ElectrumCacheDatasource.describe(
        opened: cache != null,
        rebuilt: cache?.rebuilt ?? false,
        prefill: prefill,
        parents: parents,
      ),
    );
  } on Exception {
    return SyncPassOutcome(Err(failure), retryable: retryable);
  } finally {
    cache?.close();
    store?.close();
    electrum?.dispose();
  }
}

/// Runs under the writer lock, BEFORE recording an intent. A deferred initial
/// scan must leave no pending write and must never initialize an absent store.
Future<Result<void, SyncFailure>> checkInitialScan(SyncParams params) async {
  final descriptor = params.descriptor;
  if (descriptor is! BitcoinWalletDescriptor) return const Ok(null);
  final path = nativeWalletStoragePath(params.root, descriptor.key);
  BdkWalletStoreDatasource? store;
  try {
    store = BdkWalletStoreDatasource.load(path, descriptor);
    return checkpointHeight(store.wallet) == 0
        ? const Err(SyncInitialScanRequiredFailure())
        : const Ok(null);
  } on NativeStoreMissing {
    return const Err(SyncNotFoundFailure());
  } on NativeNetworkUnsupported {
    return const Err(SyncInvalidCatalogFailure());
  } on Exception {
    return const Err(SyncStorageFailure());
  } finally {
    store?.close();
  }
}

SyncMode syncModeFor(SyncParams params, int height) => params.targets.isNotEmpty
    ? SyncMode.targeted
    : params.discover
    ? SyncMode.discovery
    : height == 0
    ? SyncMode.initialScan
    : SyncMode.revealedScripts;

bdk.SyncRequest revealedRequest(bdk.Wallet wallet, int startTime) {
  final builder = wallet.startSyncWithRevealedSpksAt(startTime: startTime);
  try {
    return builder.build();
  } finally {
    builder.dispose();
  }
}

int checkpointHeight(bdk.Wallet wallet) {
  final checkpoint = wallet.latestCheckpoint();
  try {
    return checkpoint.height;
  } finally {
    checkpoint.hash.dispose();
  }
}
