import 'dart:typed_data';

import 'package:rust_bindings/bdk.dart' as bdk;

import '../datasources/bdk_electrum_datasource.dart';
import '../datasources/electrum_cache_datasource.dart';
import 'bitcoin_spend_settlement.dart';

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
    return prefillFromTransactions(cache, electrum, canonical);
  } on Exception {
    return (
      transactions: 0,
      parents: 0,
      anchors: 0,
      droppedParents: 0,
      failed: true,
    );
  } finally {
    disposeCanonical(canonical);
  }
}

ElectrumCachePrefill prefillFromTransactions(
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
        if (txidOf(tx) == txid) {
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
      : rememberParentIds(cache, electrum, ids);
}

Set<String>? _walletParentIds(bdk.Wallet wallet) {
  var canonical = <bdk.CanonicalTx>[];
  try {
    canonical = wallet.transactions();
    return parentIds(canonical);
  } on Exception {
    return null;
  } finally {
    disposeCanonical(canonical);
  }
}

Set<String>? parentIds(List<bdk.CanonicalTx> canonical) {
  try {
    final own = <String>{};
    final spent = <String>{};
    for (final entry in canonical) {
      final tx = entry.transaction;
      own.add(txidOf(tx));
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

ElectrumCacheParents rememberParentIds(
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
        if (txidOf(tx) == txid) fetched[txid] = tx.serialize();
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
