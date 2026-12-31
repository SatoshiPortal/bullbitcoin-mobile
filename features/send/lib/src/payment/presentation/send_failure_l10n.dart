import 'package:send_pages/send_pages.dart'
    show SendFrozenBalance, SendPaymentIssue;
import 'package:send/src/send_localizations.dart';
import 'package:send/src/payment/presentation/payment_network_l10n.dart';
import 'package:send/src/payment/domain/send_failure.dart';
import 'package:flutter/widgets.dart';

extension SendFailureL10n on SendFailure {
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
    SendLnurlDescriptionHashMismatchFailure() => const SendPaymentIssue.message(
      .lnurlDescriptionHashMismatch,
    ),
    SendLnurlProviderRejectedFailure() => const SendPaymentIssue.message(
      .lnurlProviderRejected,
    ),
    SendLnurlInvalidInvoiceFailure() => const SendPaymentIssue.message(
      .lnurlInvalidInvoice,
    ),
    SendLnurlUnavailableFailure() => const SendPaymentIssue.message(
      .lnurlUnavailable,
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
    SendAmountBelowDustFailure() => const SendPaymentIssue.message(
      .amountBelowDust,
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

  String toTranslated(
    BuildContext context, {
    String? formattedFrozenBalance,
  }) => switch (this) {
    SendPayjoinUnavailableFailure() => context.loc.appStartupErrorMessage,
    SendPayjoinPausedFailure() => context.loc.sendPayjoinSpendPaused,
    SendSpendBlockedFailure(:final busy) =>
      busy
          ? context.loc.walletSpendBusy
          : context.loc.walletSpendAwaitingObservation,
    SendInvalidPaymentRequestFailure(:final isUnsupportedQr) =>
      isUnsupportedQr
          ? context.loc.sendErrorUnsupportedQrCodeFormat
          : context.loc.sendErrorInvalidAddressOrInvoice,
    SendInvoiceExpiredFailure() => context.loc.sendErrorInvoiceExpired,
    SendInvoiceExpiryTooShortFailure() =>
      context.loc.sendErrorInvoiceExpiryTooShort,
    SendInvoiceAmountRequiredFailure() =>
      context.loc.sendErrorInvoiceMustContainAmount,
    SendLnurlLimitsUnavailableFailure() =>
      context.loc.sendLnurlLimitsUnavailable,
    SendLnurlDescriptionHashMismatchFailure() ||
    SendLnurlProviderRejectedFailure() ||
    SendLnurlInvalidInvoiceFailure() ||
    SendLnurlUnavailableFailure() => issue().localized(context.loc),
    SendLnurlNoPayableAmountFailure() => context.loc.sendLnurlNoPayableAmount,
    SendLnurlAmountOutOfBoundsFailure(:final minimumSat, :final maximumSat) =>
      context.loc.sendLnurlAmountRange(minimumSat, maximumSat),
    SendHardwareWalletFailure() =>
      context.loc.sendErrorHardwareWalletCannotSwap,
    SendInsufficientBalanceFailure() =>
      formattedFrozenBalance == null
          ? context.loc.sendErrorInsufficientBalanceForPayment
          : context.loc.sendErrorInsufficientBalanceFrozenHint(
              formattedFrozenBalance,
            ),
    SendAddressNetworkMismatchFailure() =>
      context.loc.sendErrorAddressNetworkMismatch,
    SendInsufficientFundsForFeesFailure() =>
      context.loc.sendErrorInsufficientFundsForFees,
    SendAmountBelowDustFailure() => context.loc.sendErrorAmountBelowDust,
    SendRelaunchRequiredFailure() => context.loc.networkRelaunchRequiredError,
    SendSelectedCoinsUnavailableFailure() =>
      context.loc.sendErrorSelectedCoinsUnavailable,
    SendSelectedCoinsInsufficientFailure() =>
      context.loc.sendErrorSelectedCoinsInsufficient,
    SendAmountOutOfBoundsFailure(:final minimumSat?) =>
      context.loc.sendErrorAmountBelowMinimum(minimumSat.toString()),
    SendAmountOutOfBoundsFailure(:final maximumSat?) =>
      context.loc.sendErrorAmountAboveMaximum(maximumSat.toString()),
    SendAmountOutOfBoundsFailure() =>
      context.loc.sendErrorAmountBelowSwapLimits,
    SendSwapCreationFailure() => context.loc.sendErrorSwapCreationFailed,
    SendSwapRouteUnavailableFailure(:final inNetwork?, :final outNetwork?) =>
      context.loc.swapErrorRouteUnavailable(
        inNetwork.toTranslated(context),
        outNetwork.toTranslated(context),
      ),
    SendSwapRouteUnavailableFailure() =>
      context.loc.swapErrorRouteUnavailableGeneric,
    SendRateLimitedFailure(:final retryAfter) =>
      context.loc.swapErrorRateLimited(retryAfter?.inSeconds ?? 30),
    SendConsolidationRequiredFailure() ||
    SendTransactionBuildFailure() => context.loc.sendErrorBuildFailed,
    SendFeeBelowRelayFloorFailure() => context.loc.sendErrorFeeBelowRelayFloor,
    SendFeesUnavailableFailure() => context.loc.sendErrorFeesUnavailable,
    SendExchangeOrderMismatchFailure() =>
      context.loc.sendErrorExchangeOrderMismatch,
    SendTransactionConfirmationFailure(payjoinPublicationUnknown: true) =>
      context.loc.sendPayjoinPublicationUnknown,
    SendTransactionConfirmationFailure(:final isBroadcastFailure) =>
      isBroadcastFailure
          ? context.loc.sendErrorBroadcastFailed
          : context.loc.sendErrorConfirmationFailed,
    SendPriceUnavailableFailure() =>
      context.loc.bitcoinPriceExchangeRateUnavailable,
    SendArkRouteUnavailableFailure() ||
    SendUnexpectedFailure() => context.loc.oopsSomethingWentWrong,
  };
}
