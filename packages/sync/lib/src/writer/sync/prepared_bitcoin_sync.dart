import 'package:clock/clock.dart';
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
import '../writer_session.dart' show WriterRefusal;
import 'bitcoin_cache_prefill.dart';
import 'bitcoin_spend_settlement.dart';
import 'bitcoin_sync_pass.dart';
import 'payment_observation.dart';
import 'prepared_sync_pass.dart';
import 'sync_pass.dart';

PreparedSyncPass prepareBitcoinSync(
  SyncParams params,
  BitcoinWalletDescriptor descriptor, {
  // Internal seam for testing a failed read from an otherwise readable store.
  List<bdk.CanonicalTx> Function(bdk.Wallet)? readCanonicalTransactions,
}) {
  final watch = Stopwatch()..start();
  final path = nativeWalletStoragePath(params.root, descriptor.key);
  if (BdkWalletStoreDatasource.network(descriptor.key.network) == null) {
    throw const NativeNetworkUnsupported();
  }
  ElectrumCacheDatasource? cache;
  bdk.SyncRequest? scripts;
  bdk.FullScanRequest? discovery;
  bdk.Wallet? scratch;
  var canonical = <bdk.CanonicalTx>[];
  final startTime =
      clock.now().millisecondsSinceEpoch ~/ Duration.millisecondsPerSecond;
  try {
    final BdkWalletStoreDatasource store;
    try {
      store = BdkWalletStoreDatasource.load(path, descriptor);
    } on NativeNetworkUnsupported {
      throw const WriterRefusal(SyncInvalidCatalogFailure());
    }
    try {
      final wallet = store.wallet;
      final height = checkpointHeight(wallet);
      if (!params.allowInitialScan && height == 0) {
        throw const WriterRefusal(SyncInitialScanRequiredFailure());
      }
      final mode = syncModeFor(params, height);
      final targeted = mode == SyncMode.targeted;
      final fullScan =
          mode == SyncMode.initialScan || mode == SyncMode.discovery;
      var coveredTargets = const <String>{};
      if (targeted) {
        final coverage = coveredIndices(wallet, params.targets);
        coveredTargets = coverage.targets;
        if (coveredTargets.isNotEmpty) {
          final builder = wallet.startSyncWithSpkIndices(
            externalIndices: coverage.indices.external,
            internalIndices: coverage.indices.internal,
          );
          try {
            scripts = builder.build();
          } finally {
            builder.dispose();
          }
        }
      }
      if (!targeted || coveredTargets.isNotEmpty) {
        // Open while the wallet still exists under admission: a detached fetch
        // must never recreate a sidecar after a concurrent wallet deletion.
        cache = ElectrumCacheDatasource.open(path);
      }
      var canonicallyEmpty = false;
      if (fullScan || cache != null) {
        try {
          canonical =
              readCanonicalTransactions?.call(wallet) ?? wallet.transactions();
          canonicallyEmpty = canonical.isEmpty;
        } on Exception {
          // A failed canonical read is not evidence of an empty wallet.
        }
      }
      if (!targeted) {
        if (!fullScan) scripts = revealedRequest(wallet, startTime);
        if (fullScan) {
          final builder = wallet.startFullScanAt(startTime: startTime);
          try {
            discovery = builder.build();
          } finally {
            builder.dispose();
          }
        }
      }
      final revealed = {
        for (final keychain in bdk.KeychainKind.values)
          keychain: wallet.derivationIndex(keychain: keychain),
      };
      // The full scan covers the existing revealed range even if the wallet
      // is empty. Only the two-scan path needs a scratch graph to carry newly
      // revealed scripts and expected txids into the second request.
      if (fullScan && !canonicallyEmpty) scratch = store.detach();
      return _PreparedBitcoinSync(
        params: params,
        cache: cache,
        scripts: scripts,
        discovery: discovery,
        coveredTargets: coveredTargets,
        canonical: canonical,
        mode: mode,
        watch: watch,
        revealed: revealed,
        scratch: scratch,
        startTime: startTime,
      );
    } finally {
      store.close();
    }
  } on Object {
    scripts?.dispose();
    discovery?.dispose();
    scratch?.dispose();
    disposeCanonical(canonical);
    cache?.close();
    rethrow;
  }
}

final class _PreparedBitcoinSync implements PreparedSyncPass {
  final SyncParams params;
  final ElectrumCacheDatasource? cache;
  final bdk.SyncRequest? scripts;
  final bdk.FullScanRequest? discovery;
  final Set<String> coveredTargets;
  final SyncMode mode;
  final Stopwatch watch;
  final Map<bdk.KeychainKind, int?> revealed;
  final int startTime;
  bdk.Wallet? _scratch;
  List<bdk.CanonicalTx> canonical;
  BdkElectrumDatasource? electrum;
  final updates = <bdk.Update>[];
  bdk.UpdateTransactionObservations? targetedObservations;
  @override
  bool needsRefetch = false;
  ElectrumCachePrefill? prefill;
  ElectrumCacheParents? parents;
  List<bdk.CanonicalTx>? committedTransactions;
  bdk.UpdateTransactionObservations? _finalObservations;

  _PreparedBitcoinSync({
    required this.params,
    required this.cache,
    required this.scripts,
    required this.discovery,
    required this.coveredTargets,
    required this.canonical,
    required this.mode,
    required this.watch,
    required this.revealed,
    required this.startTime,
    required this._scratch,
  });

  bool get _noOwnedTarget =>
      mode == SyncMode.targeted && coveredTargets.isEmpty;

  @override
  bool get coversFullWallet => mode != SyncMode.targeted && !_noOwnedTarget;

  @override
  Future<Result<void, SyncFailure>> fetch() async {
    if (_noOwnedTarget) return const Ok(null);
    bdk.SyncRequest? followUp;
    try {
      final client = BdkElectrumDatasource.connect(params.connection);
      electrum = client;
      try {
        if (cache case final sidecar?) {
          prefill = prefillFromTransactions(sidecar, client, canonical);
        }
      } finally {
        disposeCanonical(canonical);
        canonical = [];
      }
      final batchSize = (params.connection.stopGap ~/ 4).clamp(50, 1000);
      final targeted = mode == SyncMode.targeted;
      if (discovery case final full?) {
        final update = client.fullScanRequest(
          full,
          stopGap: params.connection.stopGap,
          batchSize: batchSize,
        );
        updates.add(update);
        if (_scratch case final wallet?) {
          try {
            // BDK clones the update while applying it; the same handle can
            // be used later under commit admission. No persistence here.
            wallet.applyUpdate(update: update);
            followUp = revealedRequest(wallet, startTime);
          } on Exception {
            return const Err(SyncStorageFailure());
          } finally {
            _closeScratch();
          }
        }
      }
      if ((followUp ?? scripts) case final request?) {
        final update = client.syncRequest(
          request,
          batchSize: batchSize,
          fetchPrevTxouts: !targeted,
        );
        updates.add(update);
        if (targeted) {
          targetedObservations = update.transactionObservations();
        } else {
          // The last whole-wallet request of the pass is also its last word on
          // what the server still holds: a routine pass has only this one, a
          // discovery pass ends on its revealed-script follow-up. A full scan
          // without one (empty wallet, no scratch graph) leaves nothing to
          // settle, so no absence check may run.
          _finalObservations = update.transactionObservations();
        }
      }
      return const Ok(null);
    } on bdk.SpkIndexException {
      return const Err(SyncStorageFailure());
    } on Exception {
      return const Err(SyncConnectionFailure());
    } finally {
      followUp?.dispose();
      _closeScratch();
    }
  }

  void _closeScratch() {
    final scratch = _scratch;
    _scratch = null;
    scratch?.dispose();
  }

  @override
  Future<SyncPassOutcome> commit(
    PublicWalletDescriptor descriptor,
    int? issuedReceiveIndex, {
    required void Function() markMutation,
    required void Function(bool) reportChanges,
    Set<String> protectedLocalBroadcasts = const {},
    void Function(Set<String> listedTxids)? reportListedTxids,
    void Function(Set<String> conflictTxids)? reportConflictTxids,
  }) async {
    if (descriptor is! BitcoinWalletDescriptor) {
      return SyncPassOutcome.failed(const SyncInvalidCatalogFailure());
    }
    BdkWalletStoreDatasource? fresh;
    try {
      final path = nativeWalletStoragePath(params.root, descriptor.key);
      fresh = BdkWalletStoreDatasource.load(path, descriptor);
      final wallet = fresh.wallet;
      for (final keychain in bdk.KeychainKind.values) {
        if (revealed[keychain] != wallet.derivationIndex(keychain: keychain)) {
          needsRefetch = true;
          return SyncPassOutcome.failed(const SyncBusyFailure());
        }
      }
      if (_noOwnedTarget) {
        // No owned target. No request, sidecar or update was created.
        reportChanges(false);
        return SyncPassOutcome(
          Ok(SyncCompletion(mode, watch.elapsed)),
          retryable: false,
        );
      }
      final observations = targetedObservations;
      if (updates.isEmpty ||
          (mode == SyncMode.targeted && observations == null)) {
        return SyncPassOutcome.failed(const SyncStorageFailure());
      }
      markMutation();
      final sparedCandidates =
          protectedLocalBroadcasts.isNotEmpty && _finalObservations != null
          ? _collectSparedCandidates(wallet, protectedLocalBroadcasts)
          : const <String, SparedBroadcastCandidate>{};
      UpdateRejection? finalRejection;
      try {
        int? fullScanTip;
        for (final (index, update) in updates.indexed) {
          // Native rejection is part of applying an update: BDK drops an
          // invalid transaction and keeps the transactions it conflicts with.
          // Only the last update is the response this pass settles against,
          // so only its rejection may protect a shared input or disqualify an
          // observation: an earlier scan's rejection says nothing about what
          // the final response listed or held.
          finalRejection = releaseWalletEvents(
            wallet.applyUpdateEvents(update: update),
          );
          if (discovery != null) {
            final height = checkpointHeight(wallet);
            if (index == 0) {
              fullScanTip = height;
            } else if (fullScanTip != null && height < fullScanTip) {
              // Do not persist a tip below the just-applied full scan.
              needsRefetch = true;
              return SyncPassOutcome.failed(const SyncBusyFailure());
            }
          }
        }
      } on bdk.CannotConnectException {
        // The earlier update may already have staged work. Discard the
        // entire wallet without persisting, but invalidate the revision like
        // any failed native mutation. Never publish evidence from this try.
        needsRefetch = true;
        return SyncPassOutcome.failed(const SyncBusyFailure());
      }
      final conflictTxids = applyBitcoinAbsences(
        wallet,
        path,
        startTime,
        _finalObservations,
        finalRejection?.rejectedInputs ?? const {},
        protectedLocalBroadcasts: protectedLocalBroadcasts,
        sparedCandidates: sparedCandidates,
      );
      reportChanges(fresh.persist());
      if (_finalObservations case final finalObservations?) {
        reportListedTxids?.call(finalObservations.listed.toSet());
        reportConflictTxids?.call(conflictTxids);
      }
      if (observations != null) {
        final presence = observeQueriedTargets(
          wallet,
          coveredTargets,
          observations,
        );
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
        );
      }
      if (cache != null) {
        try {
          committedTransactions = wallet.transactions();
        } on Exception {
          parents = (stored: 0, failed: true);
        }
      }
      final incoming = params.collectIncoming
          ? await collectPaymentObservation(
              () => bitcoinIncoming(wallet),
              warning: params.observationWarning,
            )
          : null;
      return SyncPassOutcome(
        Ok(SyncCompletion(mode, watch.elapsed, incomingTxids: incoming)),
        retryable: false,
      );
    } on NativeStoreMissing {
      return SyncPassOutcome.failed(const SyncNotFoundFailure());
    } on NativeNetworkUnsupported {
      return SyncPassOutcome.failed(const SyncInvalidCatalogFailure());
    } on Exception {
      return SyncPassOutcome.failed(const SyncStorageFailure());
    } finally {
      fresh?.close();
    }
  }

  @override
  Future<void> finishCache() async {
    if ((cache, electrum, committedTransactions) case (
      final sidecar?,
      final client?,
      final transactions?,
    )) {
      final ids = parentIds(transactions);
      parents = ids == null
          ? (stored: 0, failed: true)
          : rememberParentIds(sidecar, client, ids);
    }
  }

  @override
  String? get cacheDiagnostics => ElectrumCacheDatasource.describe(
    opened: cache != null,
    rebuilt: cache?.rebuilt ?? false,
    prefill: prefill,
    parents: parents,
  );

  @override
  void close() {
    watch.stop();
    _closeScratch();
    for (final update in updates) {
      update.dispose();
    }
    disposeCanonical(canonical);
    if (committedTransactions case final transactions?) {
      disposeCanonical(transactions);
    }
    scripts?.dispose();
    discovery?.dispose();
    cache?.close();
    electrum?.dispose();
  }

  Map<String, SparedBroadcastCandidate> _collectSparedCandidates(
    bdk.Wallet wallet,
    Set<String> protectedLocalBroadcasts,
  ) {
    final candidates = <String, SparedBroadcastCandidate>{};
    final existing = wallet.transactions();
    try {
      for (final tx in existing) {
        if (tx.chainPosition case bdk.UnconfirmedChainPosition(
          :final timestamp,
        )) {
          final txid = txidOf(tx.transaction);
          if (protectedLocalBroadcasts.contains(txid)) {
            candidates[txid] = (
              txid: txid,
              bytes: tx.transaction.serialize(),
              lastSeen: timestamp,
              inputs: spentOutpoints(tx.transaction),
            );
          }
        }
      }
    } finally {
      disposeCanonical(existing);
    }
    return candidates;
  }
}
