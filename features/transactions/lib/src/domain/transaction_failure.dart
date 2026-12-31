import 'package:primitives/primitives.dart' show Failure;

sealed class TransactionFailure extends Failure {
  const TransactionFailure([super.logMessage]);
}

/// The transaction list could not be assembled from wallets, swaps and orders.
final class TransactionAggregationFailure extends TransactionFailure {
  const TransactionAggregationFailure([super.logMessage]);
}

/// The requested transaction is not in the local store.
final class TransactionNotFoundFailure extends TransactionFailure {
  const TransactionNotFoundFailure([super.logMessage]);
}

/// The exchange order details could not be fetched.
final class TransactionOrderUnavailableFailure extends TransactionFailure {
  const TransactionOrderUnavailableFailure([super.logMessage]);
}

/// The swap behind an exchange order could not be read or watched.
final class TransactionSwapUnavailableFailure extends TransactionFailure {
  const TransactionSwapUnavailableFailure([super.logMessage]);
}

/// There is nothing in the selected range to export.
final class TransactionExportEmptyFailure extends TransactionFailure {
  const TransactionExportEmptyFailure([super.logMessage]);
}

/// The selected export range starts after it ends.
final class TransactionExportInvalidRangeFailure extends TransactionFailure {
  const TransactionExportInvalidRangeFailure([super.logMessage]);
}

/// The CSV could not be built or written.
final class TransactionExportFailure extends TransactionFailure {
  const TransactionExportFailure([super.logMessage]);
}

/// The payjoin original transaction is no longer available to broadcast —
/// distinct from a failed attempt, and the UI offers different wording.
final class TransactionPayjoinFallbackUnavailableFailure
    extends TransactionFailure {
  const TransactionPayjoinFallbackUnavailableFailure([super.logMessage]);
}

/// Checking for a competing transaction failed before any broadcast.
final class TransactionPayjoinVerificationFailure extends TransactionFailure {
  const TransactionPayjoinVerificationFailure([super.logMessage]);
}

/// Re-broadcasting the payjoin original transaction failed.
final class TransactionPayjoinBroadcastFailure extends TransactionFailure {
  const TransactionPayjoinBroadcastFailure([super.logMessage]);
}

/// Retrying a retained Payjoin proposal failed; the proposal stays as it was.
final class TransactionPayjoinProposalRetryFailure extends TransactionFailure {
  const TransactionPayjoinProposalRetryFailure([super.logMessage]);
}

/// More labels than the exchange accepts on one transaction.
final class TransactionLabelLimitFailure extends TransactionFailure {
  const TransactionLabelLimitFailure([super.logMessage]);
}

/// A user-triggered script-path swap claim/refund retry could not complete.
final class TransactionSwapRetryFailure extends TransactionFailure {
  const TransactionSwapRetryFailure([super.logMessage]);
}

/// The exchange has no new price for an expired order.
final class TransactionOrderNotRefreshableFailure extends TransactionFailure {
  const TransactionOrderNotRefreshableFailure([super.logMessage]);
}

/// Refreshing or cancelling an order did not go through.
final class TransactionOrderActionFailure extends TransactionFailure {
  const TransactionOrderActionFailure([super.logMessage]);
}

/// Catch-all. [logMessage] is for logs ONLY and MUST never reach the UI.
final class TransactionUnexpectedFailure extends TransactionFailure {
  const TransactionUnexpectedFailure([super.logMessage]);
}
