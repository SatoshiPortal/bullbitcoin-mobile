import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:bull_ui/pages.dart' show SendFrozenBalance, SendPaymentIssue;
import 'package:send/src/payment/domain/send_failure.dart';
import 'package:flutter/widgets.dart';

extension SendFailureL10n on SendFailure {
  String toTranslated(
    BuildContext context, {
    SendFrozenBalance? frozenBalance,
  }) =>
      issue(frozenBalance: frozenBalance)
          .localized(BullUiLocalizations.of(context));

  SendPaymentIssue issue({SendFrozenBalance? frozenBalance}) => switch (this) {
    SendPayjoinUnavailableFailure() => const SendPaymentIssue.message(
      .unavailable,
    ),
    SendPayjoinPausedFailure() => const SendPaymentIssue.message(
      .payjoinPaused,
    ),
    SendSpendBlockedFailure(:final busy) => SendPaymentIssue.message(
      busy ? .busy : .awaitingObservation,
    ),
    SendInvalidPaymentRequestFailure(:final isUnsupportedQr) =>
      SendPaymentIssue.message(
        isUnsupportedQr ? .unsupportedQr : .invalidDestination,
      ),
    SendInvoiceExpiredFailure() => const SendPaymentIssue.message(
      .invoiceExpired,
    ),
    SendInvoiceExpiryTooShortFailure() => const SendPaymentIssue.message(
      .invoiceExpiryTooShort,
    ),
    SendInvoiceAmountRequiredFailure() => const SendPaymentIssue.message(
      .invoiceRequiresAmount,
    ),
    SendLnurlLimitsUnavailableFailure() => const SendPaymentIssue.message(
      .lnurlLimitsUnavailable,
    ),
    SendLnurlNoPayableAmountFailure() => const SendPaymentIssue.message(
      .lnurlNoPayableAmount,
    ),
    SendLnurlAmountOutOfBoundsFailure(:final minimumSat, :final maximumSat) =>
      SendPaymentIssue.lnurlRange(minimumSat, maximumSat),
    SendHardwareWalletFailure() => const SendPaymentIssue.message(
      .hardwareCannotSwap,
    ),
    SendInsufficientBalanceFailure() =>
      frozenBalance == null
          ? const SendPaymentIssue.message(.insufficientBalance)
          : SendPaymentIssue.frozenBalance(frozenBalance),
    SendAddressNetworkMismatchFailure() => const SendPaymentIssue.message(
      .networkMismatch,
    ),
    SendInsufficientFundsForFeesFailure() => const SendPaymentIssue.message(
      .insufficientFees,
    ),
    SendRelaunchRequiredFailure() => const SendPaymentIssue.message(
      .relaunchRequired,
    ),
    SendSelectedCoinsUnavailableFailure() => const SendPaymentIssue.message(
      .selectedCoinsUnavailable,
    ),
    SendSelectedCoinsInsufficientFailure() => const SendPaymentIssue.message(
      .selectedCoinsInsufficient,
    ),
    SendAmountOutOfBoundsFailure(:final minimumSat?) =>
      SendPaymentIssue.minimum(minimumSat),
    SendAmountOutOfBoundsFailure(:final maximumSat?) =>
      SendPaymentIssue.maximum(maximumSat),
    SendAmountOutOfBoundsFailure() => const SendPaymentIssue.message(
      .amountOutsideSwapLimits,
    ),
    SendSwapCreationFailure() => const SendPaymentIssue.message(
      .swapCreationFailed,
    ),
    SendSwapRouteUnavailableFailure(:final inNetwork?, :final outNetwork?) =>
      SendPaymentIssue.swapRoute(inNetwork, outNetwork),
    SendSwapRouteUnavailableFailure() => const SendPaymentIssue.message(
      .swapRouteUnavailable,
    ),
    SendRateLimitedFailure(:final retryAfter) => SendPaymentIssue.retryIn(
      retryAfter?.inSeconds ?? 30,
    ),
    SendConsolidationRequiredFailure() || SendTransactionBuildFailure() =>
      const SendPaymentIssue.message(.buildFailed),
    SendFeeBelowRelayFloorFailure() => const SendPaymentIssue.message(
      .feeBelowRelayFloor,
    ),
    SendFeesUnavailableFailure() => const SendPaymentIssue.message(
      .feesUnavailable,
    ),
    SendExchangeOrderMismatchFailure() => const SendPaymentIssue.message(
      .exchangeOrderMismatch,
    ),
    SendTransactionConfirmationFailure(payjoinPublicationUnknown: true) =>
      const SendPaymentIssue.message(.payjoinPublicationUnknown),
    SendTransactionConfirmationFailure(:final isBroadcastFailure) =>
      SendPaymentIssue.message(
        isBroadcastFailure ? .broadcastFailed : .confirmationFailed,
      ),
    SendPriceUnavailableFailure() => const SendPaymentIssue.message(
      .priceUnavailable,
    ),
    SendArkRouteUnavailableFailure() ||
    SendUnexpectedFailure() => const SendPaymentIssue.message(.unexpected),
  };
}
