import 'dart:math' as math;
import 'dart:typed_data';

import 'package:rust_bindings/bdk.dart' as bdk;

import '../../domain/sync_transaction_target.dart';
import '../datasources/bdk_wallet_store_datasource.dart';

Set<String> bitcoinIncoming(bdk.Wallet wallet) {
  final incoming = <String>{};
  final canonical = wallet.transactions();
  try {
    for (final tx in canonical) {
      final amounts = wallet.sentAndReceived(tx: tx.transaction);
      try {
        if (amounts.received.toSat() > amounts.sent.toSat()) {
          incoming.add(txidOf(tx.transaction));
        }
      } finally {
        amounts.received.dispose();
        amounts.sent.dispose();
      }
    }
  } finally {
    disposeCanonical(canonical);
  }
  return incoming;
}

String _outpoint(bdk.OutPoint outpoint) => '${outpoint.txid}:${outpoint.vout}';

/// Returns the outpoints [tx] spends, freed from their native handles.
Set<String> spentOutpoints(bdk.Transaction tx) {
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
typedef UpdateRejection = ({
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
UpdateRejection releaseWalletEvents(List<bdk.WalletEvent> events) {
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
        rejectedInputs.addAll(spentOutpoints(event.tx));
        event.txid.dispose();
        event.tx.dispose();
    }
  }
  return (rejectedTxids: rejectedTxids, rejectedInputs: rejectedInputs);
}

String txidOf(bdk.Transaction tx) {
  final id = tx.computeTxid();
  try {
    return id.toString();
  } finally {
    id.dispose();
  }
}

void _disposeChainPosition(bdk.ChainPosition chainPosition) {
  if (chainPosition case bdk.ConfirmedChainPosition(
    :final confirmationBlockTime,
    :final transitively,
  )) {
    confirmationBlockTime.blockId.hash.dispose();
    transitively?.dispose();
  }
}

void disposeCanonical(List<bdk.CanonicalTx> transactions) {
  for (final tx in transactions) {
    tx.transaction.dispose();
    _disposeChainPosition(tx.chainPosition);
  }
}

typedef SpkIndices = ({List<int> external, List<int> internal});

typedef TargetCoverage = ({SpkIndices indices, Set<String> targets});

/// The wallet's own derivation indices the pass must cover to judge [targets],
/// and which targets those indices actually cover.
///
/// A target is covered as soon as one of its outputs or spent inputs resolves
/// to a revealed derivation index: a proposal carries counterparty outputs and
/// sender inputs this wallet owns nothing of. Unresolved scripts or outpoints
/// are never guessed.
TargetCoverage coveredIndices(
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
    (switch (keychain) {
      bdk.KeychainKind.external_ => external,
      bdk.KeychainKind.internal => internal,
    }).add(index);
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
        _disposeChainPosition(output.chainPosition);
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
({Set<String> visible, Set<String> conclusive}) observeQueriedTargets(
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
        _disposeChainPosition(tx.chainPosition);
      }
    } finally {
      txid.dispose();
    }
  }
  return (visible: visible, conclusive: conclusive);
}

typedef SparedBroadcastCandidate = ({
  String txid,
  Uint8List bytes,
  int? lastSeen,
  Set<String> inputs,
});

/// Settles canonical unconfirmed transactions absent from the final whole-wallet
/// response, sparing candidates spending [rejectedInputs] or entries in
/// [protectedLocalBroadcasts] unless a listed transaction conflicts on an input.
/// Rechecks the canonical graph after evictions so hidden conflicts surface.
Set<String> applyBitcoinAbsences(
  bdk.Wallet wallet,
  String walletPath,
  int startTime,
  bdk.UpdateTransactionObservations? observations,
  Set<String> rejectedInputs, {
  required Set<String> protectedLocalBroadcasts,
  Map<String, SparedBroadcastCandidate> sparedCandidates = const {},
}) {
  if (observations == null) return const {};
  final listed = {for (final txid in observations.listed) txid.toLowerCase()};
  final listedSpentOutpoints = <String>{};
  final foundListedTxids = <String>{};
  final conflictTxids = <String>{};
  void recordListed(bdk.Transaction tx) {
    final txid = txidOf(tx);
    if (listed.contains(txid)) {
      foundListedTxids.add(txid);
      listedSpentOutpoints.addAll(spentOutpoints(tx));
    }
  }

  void collectStaged() {
    final staged = wallet.staged();
    try {
      final graph = staged?.txGraphChangeset();
      if (graph == null) return;
      for (final tx in graph.txs) {
        try {
          recordListed(tx);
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
    } finally {
      staged?.dispose();
    }
  }

  void restoreSpared() {
    final remaining = wallet.transactions();
    final Set<String> canonicalTxids;
    try {
      canonicalTxids = {for (final tx in remaining) txidOf(tx.transaction)};
    } finally {
      disposeCanonical(remaining);
    }
    final toRestore = <bdk.UnconfirmedTx>[];
    try {
      for (final candidate in sparedCandidates.values) {
        if (canonicalTxids.contains(candidate.txid) ||
            listed.contains(candidate.txid)) {
          continue;
        }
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

  if (protectedLocalBroadcasts.isNotEmpty) collectStaged();
  var checkedStoredConflicts = false;
  final attempted = <String>{};
  while (true) {
    final canonical = wallet.transactions();
    final evicted = <bdk.EvictedTx>[];
    try {
      if (protectedLocalBroadcasts.isNotEmpty) {
        for (final tx in canonical) {
          recordListed(tx.transaction);
        }
        if (!checkedStoredConflicts) {
          checkedStoredConflicts = true;
          final missing = listed.difference(foundListedTxids);
          if (missing.isNotEmpty) {
            final stored = BdkWalletStoreDatasource.storedSpentOutpoints;
            listedSpentOutpoints.addAll(stored(walletPath, missing));
          }
        }
      }
      for (final tx in canonical) {
        final pos = tx.chainPosition;
        if (pos is! bdk.UnconfirmedChainPosition) continue;
        final txid = txidOf(tx.transaction);
        if (!attempted.add(txid) || listed.contains(txid)) continue;
        final inputs = spentOutpoints(tx.transaction);
        if (inputs.any(rejectedInputs.contains)) continue;
        var isProtectedConflict = false;
        if (protectedLocalBroadcasts.contains(txid)) {
          if (!inputs.any(listedSpentOutpoints.contains)) continue;
          conflictTxids.add(txid);
          isProtectedConflict = true;
        }
        final evictedAt = isProtectedConflict
            ? math.max(startTime, pos.timestamp ?? startTime)
            : startTime;
        evicted.add(
          bdk.EvictedTx(
            txid: bdk.Txid.fromString(hex: txid),
            evictedAt: evictedAt,
          ),
        );
      }
      if (evicted.isEmpty) break;
      wallet.applyEvictedTxs(evictedTxs: evicted);
    } finally {
      for (final eviction in evicted) {
        eviction.txid.dispose();
      }
      disposeCanonical(canonical);
    }
  }
  if (sparedCandidates.isNotEmpty) restoreSpared();
  return conflictTxids;
}
