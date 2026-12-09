import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:primitives/primitives.dart';

import '../../../domain/public_wallet_descriptor.dart';
import '../../../domain/sync_completion.dart';
import '../../../domain/sync_failure.dart';
import '../../../domain/sync_transaction_target.dart';
import '../../native_store_paths.dart';
import '../datasources/bdk_electrum_datasource.dart';
import '../datasources/bdk_wallet_store_datasource.dart';
import '../datasources/electrum_cache_datasource.dart';
import '../datasources/native_store_errors.dart';
import '../writer_session.dart' show WriterRefusal;
import 'payment_observation.dart';
import 'prepared_sync_pass.dart';
import 'sync_pass.dart';

/// The synchronous Bitcoin pass for foreground adoption. Admitted wallets
/// use [prepareBitcoinSync] instead.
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
    final checkpoint = wallet.latestCheckpoint();
    final height = checkpoint.height;
    checkpoint.hash.dispose();
    final mode = targeted
        ? SyncMode.targeted
        : params.discover
        ? SyncMode.discovery
        : height == 0
        ? SyncMode.initialScan
        : SyncMode.revealedScripts;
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
      final coverage = _coveredIndices(wallet, targets);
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
      final presence = _targetPresence(wallet, coverage.targets, observations);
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
            () => _bitcoinIncoming(wallet),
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
    return _checkpointHeight(store.wallet) == 0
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

/// Seeds the client before a scan with the wallet's transactions, its direct
/// confirmation anchors and the stored parents whose bytes still hash to
/// their txid; the others are dropped. A transitive anchor carries a
/// descendant's block, not the transaction's, so it is never passed.
/// The server still answers every script history and header request, so
/// discovery and reorg handling are unchanged.
ElectrumCachePrefill prefillFromCache(
  ElectrumCacheDatasource cache,
  BdkElectrumDatasource electrum,
  bdk.Wallet wallet,
) {
  var canonical = <bdk.CanonicalTx>[];
  try {
    canonical = wallet.transactions();
    return _prefillFromTransactions(cache, electrum, canonical);
  } on Exception {
    return (
      transactions: 0,
      parents: 0,
      anchors: 0,
      droppedParents: 0,
      failed: true,
    );
  } finally {
    _disposeCanonical(canonical);
  }
}

ElectrumCachePrefill _prefillFromTransactions(
  ElectrumCacheDatasource cache,
  BdkElectrumDatasource electrum,
  List<bdk.CanonicalTx> canonical,
) {
  final parents = <bdk.Transaction>[];
  final anchors = <bdk.TxAnchor>[];
  var transactions = 0;
  var anchorCount = 0;
  var dropped = 0;
  try {
    final corrupt = <String>[];
    for (final (txid, raw) in cache.storedParents()) {
      bdk.Transaction? tx;
      try {
        tx = bdk.Transaction(transactionBytes: raw);
        if (_txid(tx) == txid) {
          parents.add(tx);
          tx = null;
          continue;
        }
      } catch (_) {
        // Unparsable bytes are dropped below.
      } finally {
        tx?.dispose();
      }
      corrupt.add(txid);
    }
    cache.dropParents(corrupt);
    dropped = corrupt.length;
    transactions = canonical.length;
    electrum.populateTxCache([
      for (final tx in canonical) tx.transaction,
      ...parents,
    ]);
    for (final tx in canonical) {
      if (tx.chainPosition case bdk.ConfirmedChainPosition(
        transitively: null,
        :final confirmationBlockTime,
      )) {
        anchors.add(
          bdk.TxAnchor(
            txid: tx.transaction.computeTxid(),
            anchor: confirmationBlockTime,
          ),
        );
      }
    }
    anchorCount = anchors.length;
    electrum.populateAnchorCache(anchors);
    return (
      transactions: transactions,
      parents: parents.length,
      anchors: anchorCount,
      droppedParents: dropped,
      failed: false,
    );
  } catch (_) {
    // A client without a prefill still syncs, it only downloads more.
    return (
      transactions: transactions,
      parents: parents.length,
      anchors: anchorCount,
      droppedParents: dropped,
      failed: true,
    );
  } finally {
    for (final anchor in anchors) {
      anchor.txid.dispose();
    }
    for (final parent in parents) {
      parent.dispose();
    }
  }
}

/// Stores the parents of the wallet's transactions after a scan, all or
/// none. [electrum] must be the client that scanned with previous outputs:
/// it answers from its cache.
ElectrumCacheParents rememberParents(
  ElectrumCacheDatasource cache,
  BdkElectrumDatasource electrum,
  bdk.Wallet wallet,
) {
  final ids = _walletParentIds(wallet);
  return ids == null
      ? (stored: 0, failed: true)
      : _rememberParentIds(cache, electrum, ids);
}

Set<String>? _walletParentIds(bdk.Wallet wallet) {
  var canonical = <bdk.CanonicalTx>[];
  try {
    canonical = wallet.transactions();
    return _parentIds(canonical);
  } on Exception {
    return null;
  } finally {
    _disposeCanonical(canonical);
  }
}

Set<String>? _parentIds(List<bdk.CanonicalTx> canonical) {
  try {
    final own = <String>{};
    final spent = <String>{};
    for (final entry in canonical) {
      final tx = entry.transaction;
      own.add(_txid(tx));
      if (tx.isCoinbase()) continue;
      for (final input in tx.input()) {
        try {
          spent.add(input.previousOutput.txid.toString());
        } finally {
          input.previousOutput.txid.dispose();
          input.scriptSig.dispose();
        }
      }
    }
    return spent.difference(own);
  } on Exception {
    return null;
  }
}

ElectrumCacheParents _rememberParentIds(
  ElectrumCacheDatasource cache,
  BdkElectrumDatasource electrum,
  Set<String> ids,
) {
  try {
    final missing = ids.difference(cache.knownParents());
    if (missing.isEmpty) return (stored: 0, failed: false);
    final fetched = <String, Uint8List>{};
    for (final txid in missing) {
      final id = bdk.Txid.fromString(hex: txid);
      final bdk.Transaction tx;
      try {
        tx = electrum.fetchTx(id);
      } finally {
        id.dispose();
      }
      try {
        if (_txid(tx) == txid) fetched[txid] = tx.serialize();
      } finally {
        tx.dispose();
      }
    }
    cache.storeParents(fetched);
    return (stored: fetched.length, failed: false);
  } catch (_) {
    // The next scan downloads the parents again and retries.
    return (stored: 0, failed: true);
  }
}

Set<String> _bitcoinIncoming(bdk.Wallet wallet) {
  final incoming = <String>{};
  final canonical = wallet.transactions();
  try {
    for (final tx in canonical) {
      final amounts = wallet.sentAndReceived(tx: tx.transaction);
      try {
        if (amounts.received.toSat() > amounts.sent.toSat()) {
          final id = tx.transaction.computeTxid();
          try {
            incoming.add(id.toString());
          } finally {
            id.dispose();
          }
        }
      } finally {
        amounts.received.dispose();
        amounts.sent.dispose();
      }
    }
  } finally {
    _disposeCanonical(canonical);
  }
  return incoming;
}

String _outpoint(bdk.OutPoint outpoint) => '${outpoint.txid}:${outpoint.vout}';

/// Returns the outpoints [tx] spends, freed from their native handles.
Set<String> _spentOutpoints(bdk.Transaction tx) {
  final inputs = <String>{};
  for (final input in tx.input()) {
    inputs.add(_outpoint(input.previousOutput));
    input.previousOutput.txid.dispose();
    input.scriptSig.dispose();
  }
  return inputs;
}

/// What one applied update rejected: the transactions themselves and the
/// outpoints they spent.
typedef _UpdateRejection = ({
  Set<String> rejectedTxids,
  Set<String> rejectedInputs,
});

/// Frees every native handle carried by [events] and returns what the update
/// rejected.
///
/// BDK removes a rejected transaction from the update and filters out the
/// evictions of the transactions it conflicts with. The absence check must
/// therefore leave those winners alone: the server's silence about them is the
/// invalid conflict's, not this pass's evidence. A rejected transaction is
/// also not an observation, even when the wallet still holds a valid body of
/// its own under that id.
_UpdateRejection _releaseWalletEvents(List<bdk.WalletEvent> events) {
  final rejectedTxids = <String>{};
  final rejectedInputs = <String>{};
  for (final event in events) {
    switch (event) {
      case bdk.ChainTipChangedWalletEvent():
        event.oldTip.hash.dispose();
        event.newTip.hash.dispose();
      case bdk.TxConfirmedWalletEvent():
        event.txid.dispose();
        event.tx.dispose();
        event.blockTime.blockId.hash.dispose();
        event.oldBlockTime?.blockId.hash.dispose();
      case bdk.TxUnconfirmedWalletEvent():
        event.txid.dispose();
        event.tx.dispose();
        event.oldBlockTime?.blockId.hash.dispose();
      case bdk.TxReplacedWalletEvent():
        event.txid.dispose();
        event.tx.dispose();
        for (final conflict in event.conflicts) {
          conflict.txid.dispose();
        }
      case bdk.TxDroppedWalletEvent():
        event.txid.dispose();
        event.tx.dispose();
      case bdk.TxRejectedWalletEvent():
        rejectedTxids.add(event.txid.toString());
        rejectedInputs.addAll(_spentOutpoints(event.tx));
        event.txid.dispose();
        event.tx.dispose();
    }
  }
  return (rejectedTxids: rejectedTxids, rejectedInputs: rejectedInputs);
}

String _txid(bdk.Transaction tx) {
  final id = tx.computeTxid();
  try {
    return id.toString();
  } finally {
    id.dispose();
  }
}

void _disposeCanonical(List<bdk.CanonicalTx> transactions) {
  for (final tx in transactions) {
    tx.transaction.dispose();
    if (tx.chainPosition case bdk.ConfirmedChainPosition(
      :final confirmationBlockTime,
      :final transitively,
    )) {
      confirmationBlockTime.blockId.hash.dispose();
      transitively?.dispose();
    }
  }
}

typedef _SpkIndices = ({List<int> external, List<int> internal});

typedef _TargetCoverage = ({_SpkIndices indices, Set<String> targets});

/// The wallet's own derivation indices the pass must cover to judge [targets],
/// and which targets those indices actually cover.
///
/// An index comes from every output script they pay, resolved by the wallet
/// itself, and from every outpoint they spend, resolved against the outputs
/// this wallet ever held, spent included. A target is covered as soon as one
/// of its components resolves to such an index: a proposal carries
/// counterparty outputs and sender inputs this wallet owns nothing of, and
/// requiring more than one owned component would leave a legitimate Payjoin
/// uncovered.
///
/// An index that cannot be resolved is not guessed: a target this wallet owns
/// no script or outpoint of is not covered, and the caller reports no proof
/// rather than evidence.
_TargetCoverage _coveredIndices(
  bdk.Wallet wallet,
  List<SyncTransactionTarget> targets,
) {
  final external = <int>{};
  final internal = <int>{};
  final covered = <String>{};
  final lastRevealed = {
    for (final keychain in bdk.KeychainKind.values)
      keychain: wallet.derivationIndex(keychain: keychain),
  };
  bool remember(bdk.KeychainKind keychain, int index) {
    // The lookahead index can recognize a script that cannot be queried by
    // startSyncWithSpkIndices yet. Never reveal it during presence checking.
    final last = lastRevealed[keychain];
    if (last == null || index > last) return false;
    switch (keychain) {
      case bdk.KeychainKind.external_:
        external.add(index);
      case bdk.KeychainKind.internal:
        internal.add(index);
    }
    return true;
  }

  final spentByOutpoint = <String, List<String>>{};
  for (final target in targets) {
    for (final outpoint in target.spentOutpoints) {
      (spentByOutpoint['${outpoint.txId}:${outpoint.vout}'] ??= <String>[]).add(
        target.txid,
      );
    }
  }
  if (spentByOutpoint.isNotEmpty) {
    for (final output in wallet.listOutput()) {
      try {
        final ownedBy = spentByOutpoint[_outpoint(output.outpoint)];
        if (ownedBy != null &&
            remember(output.keychain, output.derivationIndex)) {
          covered.addAll(ownedBy);
        }
      } finally {
        output.outpoint.txid.dispose();
        output.txout.scriptPubkey.dispose();
        output.txout.value.dispose();
        if (output.chainPosition case bdk.ConfirmedChainPosition(
          :final confirmationBlockTime,
          :final transitively,
        )) {
          confirmationBlockTime.blockId.hash.dispose();
          transitively?.dispose();
        }
      }
    }
  }
  for (final target in targets) {
    for (final script in target.outputScripts) {
      final native = bdk.Script(rawOutputScript: script);
      try {
        final derived = wallet.derivationOfSpk(spk: native);
        if (derived != null && remember(derived.keychain, derived.index)) {
          covered.add(target.txid);
        }
      } finally {
        native.dispose();
      }
    }
  }
  return (
    indices: (
      external: external.toList(growable: false),
      internal: internal.toList(growable: false),
    ),
    targets: covered,
  );
}

/// Require this update as evidence even for an existing canonical transaction.
/// A listed transaction without a valid anchor or unconfirmed observation
/// never proves presence or absence, nor does a sighting BDK did not accept
/// into the canonical graph.
({Set<String> visible, Set<String> conclusive}) _targetPresence(
  bdk.Wallet wallet,
  Set<String> queried,
  bdk.UpdateTransactionObservations observations,
) {
  final observed = {...observations.unconfirmed, ...observations.anchored};
  final listed = observations.listed.toSet();
  final visible = <String>{};
  final conclusive = <String>{};
  for (final id in queried) {
    final txid = bdk.Txid.fromString(hex: id);
    try {
      final tx = wallet.getTx(txid: txid);
      final seen = observed.contains(id);
      if (tx == null) {
        if (!seen && !listed.contains(id)) conclusive.add(id);
        continue;
      }
      try {
        if (seen) {
          visible.add(id);
          conclusive.add(id);
        }
      } finally {
        tx.transaction.dispose();
        if (tx.chainPosition case bdk.ConfirmedChainPosition(
          :final confirmationBlockTime,
          :final transitively,
        )) {
          confirmationBlockTime.blockId.hash.dispose();
          transitively?.dispose();
        }
      }
    } finally {
      txid.dispose();
    }
  }
  return (visible: visible, conclusive: conclusive);
}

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
      final height = _checkpointHeight(wallet);
      if (!params.allowInitialScan && height == 0) {
        throw const WriterRefusal(SyncInitialScanRequiredFailure());
      }
      final targeted = params.targets.isNotEmpty;
      final mode = targeted
          ? SyncMode.targeted
          : params.discover
          ? SyncMode.discovery
          : height == 0
          ? SyncMode.initialScan
          : SyncMode.revealedScripts;
      final fullScan =
          mode == SyncMode.initialScan || mode == SyncMode.discovery;
      var coveredTargets = const <String>{};
      if (targeted) {
        final coverage = _coveredIndices(wallet, params.targets);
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
        if (!fullScan) scripts = _revealedRequest(wallet, startTime);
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
    _disposeCanonical(canonical);
    cache?.close();
    rethrow;
  }
}

bdk.SyncRequest _revealedRequest(bdk.Wallet wallet, int startTime) {
  final builder = wallet.startSyncWithRevealedSpksAt(startTime: startTime);
  try {
    return builder.build();
  } finally {
    builder.dispose();
  }
}

int _checkpointHeight(bdk.Wallet wallet) {
  final checkpoint = wallet.latestCheckpoint();
  try {
    return checkpoint.height;
  } finally {
    checkpoint.hash.dispose();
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
          prefill = _prefillFromTransactions(sidecar, client, canonical);
        }
      } finally {
        _disposeCanonical(canonical);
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
            followUp = _revealedRequest(wallet, startTime);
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

  /// Settles the canonical unconfirmed transactions the final whole-wallet
  /// response of this pass does not carry, and only those.
  ///
  /// That response queried every revealed script at the pass start, so a
  /// transaction absent from its bodies is one the server no longer holds. A
  /// transaction kept by a stale anchor is settled the same way. One the native
  /// layer protected is not: [rejectedInputs] holds the outpoints spent by the
  /// transactions that response rejected, and a candidate spending one of them
  /// is what BDK chose to keep against an invalid conflict. An earlier
  /// update's rejection does not protect it.
  ///
  /// Transactions in [protectedLocalBroadcasts] are spared eviction during
  /// their post-broadcast grace window unless a listed transaction in
  /// [observations] spends one of their inputs.
  ///
  /// Recheck the canonical graph after evictions: a previously hidden conflict
  /// can surface even if neither request knew to expect it. Each txid is
  /// attempted once to bound the loop.
  Set<String> _applyAbsences(
    bdk.Wallet wallet,
    String walletPath,
    Set<String> rejectedInputs, {
    required Set<String> protectedLocalBroadcasts,
    Map<
          String,
          ({String txid, Uint8List bytes, int? lastSeen, Set<String> inputs})
        >
        sparedCandidates =
        const {},
  }) {
    final observations = _finalObservations;
    if (observations == null) return const {};
    final listed = {for (final txid in observations.listed) txid.toLowerCase()};
    final listedSpentOutpoints = <String>{};
    final foundListedTxids = <String>{};
    final conflictTxids = <String>{};
    if (protectedLocalBroadcasts.isNotEmpty) {
      final staged = wallet.staged();
      try {
        final graph = staged?.txGraphChangeset();
        if (graph != null) {
          for (final tx in graph.txs) {
            try {
              final txid = _txid(tx);
              if (listed.contains(txid)) {
                foundListedTxids.add(txid);
                listedSpentOutpoints.addAll(_spentOutpoints(tx));
              }
            } finally {
              tx.dispose();
            }
          }
          for (final entry in graph.txouts.entries) {
            entry.key.dispose();
            entry.value.scriptPubkey.dispose();
            entry.value.value.dispose();
          }
          for (final id in {
            ...graph.lastSeen.keys,
            ...graph.firstSeen.keys,
            ...graph.lastEvicted.keys,
          }) {
            id.dispose();
          }
          for (final anchor in graph.anchors) {
            anchor.txid.dispose();
            anchor.confirmationBlockTime.blockId.hash.dispose();
          }
        }
      } finally {
        staged?.dispose();
      }
    }
    var checkedStoredConflicts = false;
    final attempted = <String>{};
    while (true) {
      final canonical = wallet.transactions();
      final evicted = <bdk.EvictedTx>[];
      try {
        if (protectedLocalBroadcasts.isNotEmpty) {
          for (final tx in canonical) {
            final txid = _txid(tx.transaction);
            if (listed.contains(txid)) {
              foundListedTxids.add(txid);
              listedSpentOutpoints.addAll(_spentOutpoints(tx.transaction));
            }
          }
          if (!checkedStoredConflicts) {
            checkedStoredConflicts = true;
            final missingListed = listed.difference(foundListedTxids);
            if (missingListed.isNotEmpty) {
              listedSpentOutpoints.addAll(
                BdkWalletStoreDatasource.storedSpentOutpoints(
                  walletPath,
                  missingListed,
                ),
              );
            }
          }
        }
        for (final tx in canonical) {
          if (tx.chainPosition is! bdk.UnconfirmedChainPosition) continue;
          final txid = _txid(tx.transaction);
          if (!attempted.add(txid)) continue;
          if (listed.contains(txid)) continue;
          final inputs = _spentOutpoints(tx.transaction);
          if (inputs.any(rejectedInputs.contains)) {
            continue;
          }
          var isProtectedConflict = false;
          if (protectedLocalBroadcasts.contains(txid)) {
            if (!inputs.any(listedSpentOutpoints.contains)) {
              continue;
            }
            conflictTxids.add(txid);
            isProtectedConflict = true;
          }
          final timestamp = switch (tx.chainPosition) {
            bdk.UnconfirmedChainPosition(:final timestamp) => timestamp,
            _ => null,
          };
          final id = bdk.Txid.fromString(hex: txid);
          evicted.add(
            bdk.EvictedTx(
              txid: id,
              evictedAt: isProtectedConflict
                  ? math.max(startTime, timestamp ?? startTime)
                  : startTime,
            ),
          );
        }
        if (evicted.isEmpty) break;
        wallet.applyEvictedTxs(evictedTxs: evicted);
      } finally {
        for (final eviction in evicted) {
          eviction.txid.dispose();
        }
        _disposeCanonical(canonical);
      }
    }
    if (sparedCandidates.isNotEmpty) {
      final remaining = wallet.transactions();
      final canonicalTxids = <String>{};
      try {
        for (final tx in remaining) {
          canonicalTxids.add(_txid(tx.transaction));
        }
      } finally {
        _disposeCanonical(remaining);
      }
      final toRestore = <bdk.UnconfirmedTx>[];
      try {
        for (final candidate in sparedCandidates.values) {
          if (canonicalTxids.contains(candidate.txid)) continue;
          if (listed.contains(candidate.txid)) continue;
          if (candidate.inputs.any(listedSpentOutpoints.contains)) {
            conflictTxids.add(candidate.txid);
            continue;
          }
          toRestore.add(
            bdk.UnconfirmedTx(
              tx: bdk.Transaction(transactionBytes: candidate.bytes),
              lastSeen: math.max(candidate.lastSeen ?? 0, startTime + 1),
            ),
          );
        }
        if (toRestore.isNotEmpty) {
          wallet.applyUnconfirmedTxs(unconfirmedTxs: toRestore);
        }
      } finally {
        for (final entry in toRestore) {
          entry.tx.dispose();
        }
      }
    }
    return conflictTxids;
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
          <
            String,
            ({String txid, Uint8List bytes, int? lastSeen, Set<String> inputs})
          >{};
      if (protectedLocalBroadcasts.isNotEmpty && _finalObservations != null) {
        final existing = wallet.transactions();
        try {
          for (final tx in existing) {
            if (tx.chainPosition case bdk.UnconfirmedChainPosition(
              :final timestamp,
            )) {
              final txid = _txid(tx.transaction);
              if (protectedLocalBroadcasts.contains(txid)) {
                sparedCandidates[txid] = (
                  txid: txid,
                  bytes: tx.transaction.serialize(),
                  lastSeen: timestamp,
                  inputs: _spentOutpoints(tx.transaction),
                );
              }
            }
          }
        } finally {
          _disposeCanonical(existing);
        }
      }
      _UpdateRejection? finalRejection;
      try {
        int? fullScanTip;
        for (final (index, update) in updates.indexed) {
          // Native rejection is part of applying an update: BDK drops an
          // invalid transaction and keeps the transactions it conflicts with.
          // Only the last update is the response this pass settles against,
          // so only its rejection may protect a shared input or disqualify an
          // observation: an earlier scan's rejection says nothing about what
          // the final response listed or held.
          finalRejection = _releaseWalletEvents(
            wallet.applyUpdateEvents(update: update),
          );
          if (discovery != null) {
            final height = _checkpointHeight(wallet);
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
      final conflictTxids = _applyAbsences(
        wallet,
        path,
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
        final presence = _targetPresence(wallet, coveredTargets, observations);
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
              () => _bitcoinIncoming(wallet),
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
      final ids = _parentIds(transactions);
      parents = ids == null
          ? (stored: 0, failed: true)
          : _rememberParentIds(sidecar, client, ids);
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
    _disposeCanonical(canonical);
    if (committedTransactions case final transactions?) {
      _disposeCanonical(transactions);
    }
    scripts?.dispose();
    discovery?.dispose();
    cache?.close();
    electrum?.dispose();
  }
}
