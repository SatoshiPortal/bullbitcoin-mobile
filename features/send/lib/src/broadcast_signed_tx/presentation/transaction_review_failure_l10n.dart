import 'package:send_pages/send_pages.dart' show BroadcastReviewIssue;
import 'package:send/src/broadcast_signed_tx/domain/transaction_review_failure.dart';

/// User-facing, localized message for each [TransactionReviewFailure]. The
/// `sealed` switch makes a missing message a compile error. Never returns the
/// raw `logMessage`.
extension TransactionReviewFailureL10n on TransactionReviewFailure {
  BroadcastReviewIssue get issue => switch (this) {
    TransactionReviewFetchFailure(:final txid) => BroadcastReviewIssue.fetch(
      txid,
    ),
    TransactionReviewNoServersFailure() =>
      const BroadcastReviewIssue.noServers(),
    TransactionReviewInputResolutionFailure(:final parentTxId, :final vout) =>
      BroadcastReviewIssue.input(parentTxId, vout),
    TransactionReviewUnexpectedFailure() =>
      const BroadcastReviewIssue.unexpected(),
  };
}
