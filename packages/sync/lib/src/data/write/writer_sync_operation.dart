import 'package:primitives/primitives.dart';
import 'package:meta/meta.dart';

import '../../domain/sync_failure.dart';
import '../../domain/public_wallet_descriptor.dart';
import '../../domain/wallet_revision.dart';

/// Integration seam for lane A. Called in the isolate holding the lock, with
/// a durable sync intent already recorded. Own/load fresh native sessions here;
/// await ALL native work before returning, including failures. Never spawn a
/// worker, detach work, or use Future.timeout inside this callback. For BDK,
/// construct and invoke the writer *inside* the engine's compute worker.
///
/// Liquid must scan at least through [issuedReceiveIndex], including after a
/// repair. Ok means a completed sync, not a skipped/budget-exhausted scan.
/// Reconciliation publishes only a conservative revision, never a successful
/// sync receipt or foreground payment-seen provenance.
abstract interface class WriterSyncOperation {
  @useResult
  Future<Result<void, SyncFailure>> execute(
    PublicWalletDescriptor descriptor, {
    required int? issuedReceiveIndex,
  });
}

/// A detached pass can explicitly reject its fetched update without persisting it.
abstract interface class WriterDetachedSyncOperation
    implements WriterSyncOperation {
  bool get rejectedFetchedUpdate;
}

/// The request depends on both the graph and the spend obligations. A broadcast
/// can change the obligations without advancing the revision.
final class BitcoinSyncBasis {
  final WalletRevision stamp;
  final Map<String, Set<String>> trackedSpends;

  const BitcoinSyncBasis(this.stamp, this.trackedSpends);

  bool matches(WalletRevision current, Map<String, Set<String>> tracked) =>
      stamp == current &&
      trackedSpends.length == tracked.length &&
      trackedSpends.entries.every((entry) {
        final inputs = tracked[entry.key];
        return inputs != null &&
            inputs.length == entry.value.length &&
            inputs.containsAll(entry.value);
      });
}

/// Optional proof supplied by the engine. Unknown implementations are treated
/// as potentially mutating; set true before entering any mutating native call.
abstract interface class WriterSyncMutation {
  bool get mayHaveMutated;
}

/// Optional proof for a successful sync. False means the native persister
/// reported no changes, not merely an unchanged balance or transaction count.
/// Unknown engines and failed operations remain conservative.
abstract interface class WriterSyncChanges {
  bool get hasChanges;
}

/// Positive evidence from this pass, captured before native persistence and
/// returned only after persistence succeeds. Cached unconfirmed presence is not
/// evidence. Confirmed canonical membership reconciles native spend safety.
///
/// A tracked spend that is not seen is settled for this pass only when a
/// canonical confirmed transaction spends one of its known inputs. Unconfirmed
/// conflicts, absence and eviction prove nothing; nothing is ever forgotten.
abstract interface class WriterSyncSpendObservation {
  /// Tracked txids with their recorded inputs (`txid:vout`), empty if unknown.
  void trackSpendTransactions(Map<String, Set<String>> inputsByTxid);
  Set<String> get observedSpendTransactions;

  /// Inputs of tracked transactions seen in the wallet during this pass.
  Map<String, Set<String>> get spendTransactionInputs;
  Set<String> get settledSpendTransactions;
}

/// Optional proof that a pass looked at part of the wallet only, such as a
/// targeted pass over the scripts of a few transactions. Such a pass cannot
/// see an unconfirmed spend outside what it covered, so it does not start
/// every tracked spend from nothing: it adds the evidence it found, withdraws
/// the observation of a spend it left missing from the canonical wallet, and
/// leaves the rest as it was. Unknown implementations cover the whole wallet
/// and start every tracked spend from nothing.
abstract interface class WriterSyncCoverage {
  bool get coversPartOfWallet;

  /// Tracked spends missing from the canonical wallet once this pass applied
  /// its update, and not settled by it: their inputs look unspent again, so an
  /// earlier observation no longer protects them.
  Set<String> get absentSpendTransactions;
}
