import 'package:primitives/primitives.dart' show Failure;
import 'package:primitives/primitives.dart' show PaymentNetwork;

sealed class SendFailure extends Failure {
  const SendFailure([super.logMessage]);
}

final class SendInvalidPaymentRequestFailure extends SendFailure {
  final bool isUnsupportedQr;

  const SendInvalidPaymentRequestFailure({
    this.isUnsupportedQr = false,
    String? logMessage,
  }) : super(logMessage);
}

final class SendInvoiceExpiredFailure extends SendFailure {
  const SendInvoiceExpiredFailure([super.logMessage]);
}

final class SendInvoiceExpiryTooShortFailure extends SendFailure {
  const SendInvoiceExpiryTooShortFailure();
}

final class SendInvoiceAmountRequiredFailure extends SendFailure {
  const SendInvoiceAmountRequiredFailure([super.logMessage]);
}

final class SendLnurlLimitsUnavailableFailure extends SendFailure {
  const SendLnurlLimitsUnavailableFailure();
}

final class SendLnurlDescriptionHashMismatchFailure extends SendFailure {
  const SendLnurlDescriptionHashMismatchFailure();
}

final class SendLnurlProviderRejectedFailure extends SendFailure {
  const SendLnurlProviderRejectedFailure();
}

final class SendLnurlInvalidInvoiceFailure extends SendFailure {
  const SendLnurlInvalidInvoiceFailure();
}

final class SendLnurlUnavailableFailure extends SendFailure {
  const SendLnurlUnavailableFailure();
}

final class SendLnurlNoPayableAmountFailure extends SendFailure {
  const SendLnurlNoPayableAmountFailure();
}

final class SendLnurlAmountOutOfBoundsFailure extends SendFailure {
  final int minimumSat;
  final int maximumSat;

  const SendLnurlAmountOutOfBoundsFailure(this.minimumSat, this.maximumSat);
}

final class SendHardwareWalletFailure extends SendFailure {
  const SendHardwareWalletFailure([super.logMessage]);
}

final class SendInsufficientBalanceFailure extends SendFailure {
  const SendInsufficientBalanceFailure([super.logMessage]);
}

final class SendAmountBelowDustFailure extends SendFailure {
  const SendAmountBelowDustFailure();
}

/// The recipient address belongs to another network than the sending wallet.
final class SendAddressNetworkMismatchFailure extends SendFailure {
  const SendAddressNetworkMismatchFailure([super.logMessage]);
}

/// The amount fits the balance, but not once the network fee is added.
final class SendInsufficientFundsForFeesFailure extends SendFailure {
  const SendInsufficientFundsForFeesFailure([super.logMessage]);
}

final class SendSelectedCoinsUnavailableFailure extends SendFailure {
  const SendSelectedCoinsUnavailableFailure([super.logMessage]);
}

final class SendSelectedCoinsInsufficientFailure extends SendFailure {
  const SendSelectedCoinsInsufficientFailure([super.logMessage]);
}

final class SendAmountOutOfBoundsFailure extends SendFailure {
  final BigInt? minimumSat;
  final BigInt? maximumSat;
  final bool suggestInstantPayments;

  const SendAmountOutOfBoundsFailure({
    this.minimumSat,
    this.maximumSat,
    this.suggestInstantPayments = false,
    String? logMessage,
  }) : super(logMessage);
}

final class SendSwapCreationFailure extends SendFailure {
  const SendSwapCreationFailure([super.logMessage]);
}

final class SendSwapRouteUnavailableFailure extends SendFailure {
  final PaymentNetwork? inNetwork;
  final PaymentNetwork? outNetwork;

  const SendSwapRouteUnavailableFailure({
    this.inNetwork,
    this.outNetwork,
    String? logMessage,
  }) : super(logMessage);
}

/// Ark routing is disabled, unavailable, or incompatible with this send mode.
final class SendArkRouteUnavailableFailure extends SendFailure {
  const SendArkRouteUnavailableFailure();
}

final class SendRateLimitedFailure extends SendFailure {
  final Duration? retryAfter;

  const SendRateLimitedFailure({this.retryAfter, String? logMessage})
    : super(logMessage);
}

/// The wallet could not produce a spendable transaction for this payment.
/// Reserved for the build itself failing — BDK/LWK rejected the inputs, or the
/// PSET could not be measured.
final class SendTransactionBuildFailure extends SendFailure {
  const SendTransactionBuildFailure([super.logMessage]);
}

/// The transaction was built, but its fee lands under the network's relay
/// floor, so no node would accept it.
/// The floor itself is not carried as a field: the message deliberately does
/// not quote it, so a field would be written and never read.
final class SendFeeBelowRelayFloorFailure extends SendFailure {
  const SendFeeBelowRelayFloorFailure([super.logMessage]);
}

/// The network fee rates could not be fetched.
final class SendFeesUnavailableFailure extends SendFailure {
  const SendFeesUnavailableFailure([super.logMessage]);
}

/// The built transaction does not pay exactly the pinned Exchange order.
final class SendExchangeOrderMismatchFailure extends SendFailure {
  const SendExchangeOrderMismatchFailure([super.logMessage]);
}

final class SendTransactionConfirmationFailure extends SendFailure {
  final bool isBroadcastFailure;

  /// Set when the Payjoin start failed at the directory post after the engine
  /// persisted and armed the session: the stored row carrying this original
  /// is this payment's and can be settled with it right away.
  final String? keptPayjoinOriginalTxId;
  final bool payjoinPublicationUnknown;

  const SendTransactionConfirmationFailure({
    this.isBroadcastFailure = false,
    this.keptPayjoinOriginalTxId,
    this.payjoinPublicationUnknown = false,
    String? logMessage,
  }) : super(logMessage);
}

/// No price of bitcoin in the fiat currency: sending works without one, and
/// shows no fiat value.
final class SendPriceUnavailableFailure extends SendFailure {
  const SendPriceUnavailableFailure([super.logMessage]);
}

final class SendUnexpectedFailure extends SendFailure {
  const SendUnexpectedFailure([super.logMessage]);
}

final class SendSpendBlockedFailure extends SendFailure {
  /// The wallet is only busy with another operation: retrying shortly works.
  final bool busy;
  const SendSpendBlockedFailure({this.busy = false});
}

final class SendPayjoinUnavailableFailure extends SendFailure {
  const SendPayjoinUnavailableFailure([super.logMessage]);
}

final class SendPayjoinPausedFailure extends SendFailure {
  const SendPayjoinPausedFailure();
}

final class SendConsolidationRequiredFailure extends SendFailure {
  const SendConsolidationRequiredFailure([super.logMessage]);
}

/// The app runs on the network it launched with, not the one now selected:
/// spend preconditions cannot be read, so no swap is created.
final class SendRelaunchRequiredFailure extends SendFailure {
  const SendRelaunchRequiredFailure([super.logMessage]);
}
