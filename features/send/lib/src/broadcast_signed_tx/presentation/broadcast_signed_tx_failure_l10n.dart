import 'package:send_pages/send_pages.dart' show BroadcastSignedTxIssue;
import 'package:send/src/broadcast_signed_tx/domain/broadcast_signed_tx_failure.dart';

/// User-facing, localized message for each [BroadcastSignedTxFailure]. The
/// `sealed` switch makes a missing message a compile error. Never returns the
/// raw `logMessage`.
extension BroadcastSignedTxFailureL10n on BroadcastSignedTxFailure {
  BroadcastSignedTxIssue get issue => switch (this) {
    InvalidTransactionFailure() => BroadcastSignedTxIssue.invalidTransaction,
    PsbtFinalizationFailure() => BroadcastSignedTxIssue.psbtFinalization,
    InvalidPushTxFailure() => BroadcastSignedTxIssue.invalidPushTx,
    PushTxReadFailure() => BroadcastSignedTxIssue.unexpected,
    BroadcastFailedFailure() => BroadcastSignedTxIssue.failed,
    TransactionAlreadyInChainFailure() => BroadcastSignedTxIssue.alreadyInChain,
    TransactionRejectedFailure() => BroadcastSignedTxIssue.rejected,
    BroadcastOutcomeUnknownFailure() => BroadcastSignedTxIssue.outcomeUnknown,
    BroadcastNetworkNotEnabledFailure() =>
      BroadcastSignedTxIssue.networkNotEnabled,
    BroadcastUnexpectedFailure() => BroadcastSignedTxIssue.unexpected,
  };
}
