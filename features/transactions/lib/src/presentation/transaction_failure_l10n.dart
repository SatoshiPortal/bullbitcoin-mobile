import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:flutter/widgets.dart';

extension TransactionFailureL10n on TransactionFailure {
  String toTranslated(BuildContext context) => switch (this) {
    TransactionAggregationFailure() => context.loc.transactionListLoadingFailed,
    TransactionNotFoundFailure() || TransactionOrderUnavailableFailure() =>
      context.loc.transactionDetailLoadError,
    TransactionSwapUnavailableFailure() =>
      context.loc.transactionDetailLoadError,
    TransactionExportEmptyFailure() => context.loc.exportTransactionsEmpty,
    TransactionExportInvalidRangeFailure() =>
      context.loc.exportTransactionsInvalidDateRange,
    TransactionExportFailure() => context.loc.exportTransactionsError,
    TransactionPayjoinFallbackUnavailableFailure() =>
      context.loc.transactionPayjoinOriginalUnavailable,
    TransactionPayjoinBroadcastFailure() =>
      context.loc.transactionPayjoinBroadcastFailed,
    TransactionPayjoinProposalRetryFailure() =>
      context.loc.transactionPayjoinRetryFailed,
    TransactionLabelLimitFailure() => context.loc.transactionLabelLimitReached,
    TransactionSwapRetryFailure() =>
      context.loc.transactionDetailSwapRetryFailed,
    TransactionOrderNotRefreshableFailure() =>
      context.loc.paymentOrderNotRefreshable,
    // Never `logMessage`.
    TransactionUnexpectedFailure() ||
    TransactionOrderActionFailure() ||
    TransactionPayjoinVerificationFailure() =>
      context.loc.oopsSomethingWentWrong,
  };
}
