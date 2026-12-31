import '../generated/l10n/send_localizations.dart' show SendLocalizations;

import 'package:primitives/primitives.dart'
    show BitcoinUnit, ConvertAmount, FormatAmount, PaymentNetwork;

enum SendIssueMessage {
  unavailable,
  payjoinPaused,
  busy,
  awaitingObservation,
  invalidDestination,
  unsupportedQr,
  invoiceExpired,
  invoiceExpiryTooShort,
  invoiceRequiresAmount,
  lnurlLimitsUnavailable,
  lnurlDescriptionHashMismatch,
  lnurlProviderRejected,
  lnurlInvalidInvoice,
  lnurlUnavailable,
  lnurlNoPayableAmount,
  hardwareCannotSwap,
  insufficientBalance,
  networkMismatch,
  insufficientFees,
  amountBelowDust,
  relaunchRequired,
  selectedCoinsUnavailable,
  selectedCoinsInsufficient,
  amountOutsideSwapLimits,
  swapCreationFailed,
  swapRouteUnavailable,
  buildFailed,
  feeBelowRelayFloor,
  feesUnavailable,
  exchangeOrderMismatch,
  payjoinPublicationUnknown,
  broadcastFailed,
  confirmationFailed,
  priceUnavailable,
  unexpected,
}

typedef SendFrozenBalance = ({int sats, BitcoinUnit? unit});

/// Safe, typed input to the shared payment error presentation.
sealed class SendPaymentIssue {
  const SendPaymentIssue();

  const factory SendPaymentIssue.message(SendIssueMessage kind) = _Message;
  const factory SendPaymentIssue.lnurlRange(int min, int max) = _LnurlRange;
  const factory SendPaymentIssue.frozenBalance(SendFrozenBalance balance) =
      _FrozenBalance;
  const factory SendPaymentIssue.minimum(BigInt sats) = _Minimum;
  const factory SendPaymentIssue.maximum(BigInt sats) = _Maximum;
  const factory SendPaymentIssue.swapRoute(
    PaymentNetwork from,
    PaymentNetwork to,
  ) = _SwapRoute;
  const factory SendPaymentIssue.retryIn(int seconds) = _RetryIn;

  String localized(SendLocalizations copy) => switch (this) {
    _Message(:final kind) => _message(copy, kind),
    _LnurlRange(:final min, :final max) => copy.sendLnurlAmountRange(min, max),
    _FrozenBalance(:final balance) =>
      copy.sendErrorInsufficientBalanceFrozenHint(
        balance.unit == BitcoinUnit.sats
            ? FormatAmount.sats(balance.sats)
            : FormatAmount.btc(ConvertAmount.satsToBtc(balance.sats)),
      ),
    _Minimum(:final sats) => copy.sendErrorAmountBelowMinimum(sats.toString()),
    _Maximum(:final sats) => copy.sendErrorAmountAboveMaximum(sats.toString()),
    _SwapRoute(:final from, :final to) => copy.swapErrorRouteUnavailable(
      _network(copy, from),
      _network(copy, to),
    ),
    _RetryIn(:final seconds) => copy.swapErrorRateLimited(seconds),
  };

  String _network(SendLocalizations copy, PaymentNetwork network) =>
      switch (network) {
        PaymentNetwork.bitcoin => copy.transactionNetworkBitcoin,
        PaymentNetwork.lightning => copy.transactionNetworkLightning,
        PaymentNetwork.liquid => copy.transactionNetworkLiquid,
      };

  String _message(
    SendLocalizations copy,
    SendIssueMessage kind,
  ) => switch (kind) {
    SendIssueMessage.unavailable => copy.appStartupErrorMessage,
    SendIssueMessage.payjoinPaused => copy.sendPayjoinSpendPaused,
    SendIssueMessage.busy => copy.walletSpendBusy,
    SendIssueMessage.awaitingObservation => copy.walletSpendAwaitingObservation,
    SendIssueMessage.invalidDestination =>
      copy.sendErrorInvalidAddressOrInvoice,
    SendIssueMessage.unsupportedQr => copy.sendErrorUnsupportedQrCodeFormat,
    SendIssueMessage.invoiceExpired => copy.sendErrorInvoiceExpired,
    SendIssueMessage.invoiceExpiryTooShort =>
      copy.sendErrorInvoiceExpiryTooShort,
    SendIssueMessage.invoiceRequiresAmount =>
      copy.sendErrorInvoiceMustContainAmount,
    SendIssueMessage.lnurlLimitsUnavailable => copy.sendLnurlLimitsUnavailable,
    SendIssueMessage.lnurlDescriptionHashMismatch =>
      copy.sendLnurlDescriptionHashMismatch,
    SendIssueMessage.lnurlProviderRejected => copy.sendLnurlProviderRejected,
    SendIssueMessage.lnurlInvalidInvoice => copy.sendLnurlInvalidInvoice,
    SendIssueMessage.lnurlUnavailable => copy.sendLnurlUnavailable,
    SendIssueMessage.lnurlNoPayableAmount => copy.sendLnurlNoPayableAmount,
    SendIssueMessage.hardwareCannotSwap =>
      copy.sendErrorHardwareWalletCannotSwap,
    SendIssueMessage.insufficientBalance =>
      copy.sendErrorInsufficientBalanceForPayment,
    SendIssueMessage.networkMismatch => copy.sendErrorAddressNetworkMismatch,
    SendIssueMessage.insufficientFees => copy.sendErrorInsufficientFundsForFees,
    SendIssueMessage.amountBelowDust => copy.sendErrorAmountBelowDust,
    SendIssueMessage.relaunchRequired => copy.networkRelaunchRequiredError,
    SendIssueMessage.selectedCoinsUnavailable =>
      copy.sendErrorSelectedCoinsUnavailable,
    SendIssueMessage.selectedCoinsInsufficient =>
      copy.sendErrorSelectedCoinsInsufficient,
    SendIssueMessage.amountOutsideSwapLimits =>
      copy.sendErrorAmountBelowSwapLimits,
    SendIssueMessage.swapCreationFailed => copy.sendErrorSwapCreationFailed,
    SendIssueMessage.swapRouteUnavailable =>
      copy.swapErrorRouteUnavailableGeneric,
    SendIssueMessage.buildFailed => copy.sendErrorBuildFailed,
    SendIssueMessage.feeBelowRelayFloor => copy.sendErrorFeeBelowRelayFloor,
    SendIssueMessage.feesUnavailable => copy.sendErrorFeesUnavailable,
    SendIssueMessage.exchangeOrderMismatch =>
      copy.sendErrorExchangeOrderMismatch,
    SendIssueMessage.payjoinPublicationUnknown =>
      copy.sendPayjoinPublicationUnknown,
    SendIssueMessage.broadcastFailed => copy.sendErrorBroadcastFailed,
    SendIssueMessage.confirmationFailed => copy.sendErrorConfirmationFailed,
    SendIssueMessage.priceUnavailable =>
      copy.bitcoinPriceExchangeRateUnavailable,
    SendIssueMessage.unexpected => copy.oopsSomethingWentWrong,
  };
}

final class _Message extends SendPaymentIssue {
  final SendIssueMessage kind;
  const _Message(this.kind);
}

final class _LnurlRange extends SendPaymentIssue {
  final int min;
  final int max;
  const _LnurlRange(this.min, this.max);
}

final class _FrozenBalance extends SendPaymentIssue {
  final SendFrozenBalance balance;
  const _FrozenBalance(this.balance);
}

final class _Minimum extends SendPaymentIssue {
  final BigInt sats;
  const _Minimum(this.sats);
}

final class _Maximum extends SendPaymentIssue {
  final BigInt sats;
  const _Maximum(this.sats);
}

final class _SwapRoute extends SendPaymentIssue {
  final PaymentNetwork from;
  final PaymentNetwork to;
  const _SwapRoute(this.from, this.to);
}

final class _RetryIn extends SendPaymentIssue {
  final int seconds;
  const _RetryIn(this.seconds);
}
