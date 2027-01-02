import '../generated/l10n/transactions_localizations.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart';

import 'transaction_date_format.dart';

/// The fixed row labels of transaction, order, swap and Payjoin details.
enum TransactionDetailsLabelKind {
  date,
  transactionId,
  transferId,
  transferStatus,
  transferFee,
  bitcoinTxId,
  liquidTxId,
  orderNumber,
  orderId,
  orderType,
  toWallet,
  fromWallet,
  address,
  unconfidentialAddress,
  addressNotes,
  status,
  payinStatus,
  payoutStatus,
  payjoinStatus,
  payjoinUri,
  payinMethod,
  payoutMethod,
  payinAmount,
  payoutAmount,
  paymentDescription,
  recipient,
  referenceNumber,
  originName,
  originCedula,
  claveDeRastreo,
  cepLink,
  lightningInvoice,
  preimage,
  amountSent,
  fees,
  networkFee,
  lockupNetworkFee,
  receiveNetworkFee,
  refundNetworkFee,
  serverNetworkFees,
  payjoinFeeContribution,
  feeAdjustment,
  lockupAmount,
  totalDebit,
  amountToReceive,
  refundCredit,
  received,
  estimatedTotalFees,
  totalFees;

  String resolve(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (this) {
      date => loc.txDetailsDate,
      transferId => loc.transactionDetailLabelTransferId,
      transferStatus => loc.transactionDetailLabelTransferStatus,
      transferFee => loc.transactionDetailLabelTransferFee,
      transactionId => loc.transactionDetailLabelTransactionId,
      bitcoinTxId => loc.transactionDetailLabelBitcoinTxId,
      liquidTxId => loc.transactionDetailLabelLiquidTxId,
      orderNumber => loc.transactionDetailLabelOrderNumber,
      orderId => loc.txDetailsOrderId,
      orderType => loc.transactionDetailLabelOrderType,
      toWallet => loc.transactionDetailLabelToWallet,
      fromWallet => loc.transactionDetailLabelFromWallet,
      address => loc.transactionDetailLabelAddress,
      unconfidentialAddress => loc.txDetailsUnconfidentialAddress,
      addressNotes => loc.transactionDetailLabelAddressNotes,
      status => loc.transactionDetailLabelStatus,
      payinStatus => loc.transactionDetailLabelPayinStatus,
      payoutStatus => loc.transactionDetailLabelPayoutStatus,
      payjoinStatus => loc.transactionDetailLabelPayjoinStatus,
      payjoinUri => loc.txDetailsPayjoinUri,
      payinMethod => loc.transactionDetailLabelPayinMethod,
      payoutMethod => loc.transactionDetailLabelPayoutMethod,
      payinAmount => loc.transactionDetailLabelPayinAmount,
      payoutAmount => loc.transactionDetailLabelPayoutAmount,
      paymentDescription => loc.transactionDetailLabelPaymentDescription,
      recipient => loc.transactionDetailLabelRecipient,
      referenceNumber => loc.transactionOrderLabelReferenceNumber,
      originName => loc.transactionOrderLabelOriginName,
      originCedula => loc.transactionOrderLabelOriginCedula,
      claveDeRastreo => loc.transactionOrderLabelClaveDeRastreo,
      cepLink => loc.transactionOrderLabelCepLink,
      lightningInvoice => loc.txDetailsLightningInvoice,
      preimage => loc.transactionLabelPreimage,
      amountSent => loc.transactionDetailLabelAmountSent,
      fees => loc.txDetailsFees,
      networkFee => loc.txDetailsNetworkFee,
      lockupNetworkFee => loc.txDetailsLockupNetworkFee,
      receiveNetworkFee => loc.transactionLabelReceiveNetworkFee,
      refundNetworkFee => loc.txDetailsRefundNetworkFee,
      serverNetworkFees => loc.transactionLabelServerNetworkFees,
      payjoinFeeContribution =>
        loc.transactionDetailLabelPayjoinFeeContribution,
      feeAdjustment => loc.txDetailsFeeAdjustment,
      lockupAmount => loc.txDetailsLockupAmount,
      totalDebit => loc.txDetailsTotalDebit,
      amountToReceive => loc.txDetailsAmountToReceive,
      refundCredit => loc.txDetailsRefundCredit,
      received => loc.txDetailsReceived,
      estimatedTotalFees => loc.txDetailsEstimatedTotalFees,
      totalFees => loc.txDetailsTotalFees,
    };
  }
}

/// A details label: one of the fixed labels, a label that names a wallet, or
/// wording the app supplies because its store-constrained vocabulary changes
/// the words per store (swap and transfer terms).
sealed class TransactionDetailsLabel {
  const TransactionDetailsLabel();

  const factory TransactionDetailsLabel.kind(TransactionDetailsLabelKind kind) =
      _KnownLabel;

  /// "From {wallet}" for a debit taken from the named wallet.
  const factory TransactionDetailsLabel.fromNamedWallet(String wallet) =
      _FromWalletLabel;

  const factory TransactionDetailsLabel.text(String text) = _TextLabel;

  /// The swap provider's fee, naming its rate when [percent] is known.
  /// [percent] is in percent units: 0.25 means 0.25%.
  const factory TransactionDetailsLabel.transferFee({double? percent}) =
      _TransferFeeLabel;

  String resolve(BuildContext context);

  /// Whether the longer wording takes the wider label column.
  bool get wide => false;
}

final class _KnownLabel extends TransactionDetailsLabel {
  final TransactionDetailsLabelKind kind;

  const _KnownLabel(this.kind);

  @override
  String resolve(BuildContext context) => kind.resolve(context);

  @override
  bool get wide =>
      kind == TransactionDetailsLabelKind.liquidTxId ||
      kind == TransactionDetailsLabelKind.bitcoinTxId;
}

final class _TransferFeeLabel extends TransactionDetailsLabel {
  final double? percent;

  const _TransferFeeLabel({this.percent});

  @override
  String resolve(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (FormatAmount.percent(
      percent,
      locale: bullDateLocale(context),
    )) {
      final rate? => loc.transactionDetailLabelTransferFeeWithRate(rate),
      null => loc.transactionDetailLabelTransferFee,
    };
  }
}

final class _FromWalletLabel extends TransactionDetailsLabel {
  final String wallet;

  const _FromWalletLabel(this.wallet);

  @override
  String resolve(BuildContext context) =>
      TransactionsLocalizations.of(context).txDetailsFromWallet(wallet);

  @override
  bool get wide => true;
}

final class _TextLabel extends TransactionDetailsLabel {
  final String text;

  const _TextLabel(this.text);

  @override
  String resolve(BuildContext context) => text;
}

/// The fixed page headings of transaction details.
enum TransactionDetailsTitleKind {
  bitcoinPayment,
  liquidPayment,
  incomingPayment,
  sent,
  received,
  transfer,
  transferRefunded,
  refund,
  lightningPayment,
  lightningReceive,
  sentViaLightning,
  payjoinRequest,
  payjoinPaused,
  payjoinExpired,
  payjoinSent,
  payjoinReceived,
  bitcoinPurchase,
  bitcoinBuyExpired,
  boughtBitcoin,
  bitcoinSale,
  soldBitcoin,
  exchangeOrder,
  generic;

  String resolve(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (this) {
      bitcoinPayment => loc.txDetailsBitcoinPayment,
      liquidPayment => loc.txDetailsLiquidPayment,
      incomingPayment => loc.txDetailsIncomingPayment,
      sent => loc.txDetailsSent,
      received => loc.txDetailsReceived,
      transfer => loc.txDetailsTransfer,
      transferRefunded => loc.txDetailsTransferRefunded,
      refund => loc.txDetailsRefund,
      lightningPayment => loc.txDetailsLightningPayment,
      lightningReceive => loc.txDetailsLightningReceive,
      sentViaLightning => loc.txDetailsSentViaLightning,
      payjoinRequest => loc.txDetailsPayjoinRequest,
      payjoinPaused => loc.txDetailsPayjoinPaused,
      payjoinExpired => loc.txDetailsPayjoinExpired,
      payjoinSent => loc.txDetailsPayjoinSent,
      payjoinReceived => loc.txDetailsPayjoinReceived,
      bitcoinPurchase => loc.txDetailsBitcoinPurchase,
      bitcoinBuyExpired => loc.txDetailsBitcoinBuyExpired,
      boughtBitcoin => loc.txDetailsBoughtBitcoin,
      bitcoinSale => loc.txDetailsBitcoinSale,
      soldBitcoin => loc.txDetailsSoldBitcoin,
      exchangeOrder => loc.txDetailsExchangeOrder,
      generic => loc.transactionDetailTitle,
    };
  }
}

/// A details heading: one of the fixed headings, or the name an exchange order
/// type carries when it has no fixed heading.
sealed class TransactionDetailsTitle {
  const TransactionDetailsTitle();

  const factory TransactionDetailsTitle.kind(TransactionDetailsTitleKind kind) =
      _KnownTitle;

  const factory TransactionDetailsTitle.text(String text) = _TextTitle;

  String resolve(BuildContext context);
}

final class _KnownTitle extends TransactionDetailsTitle {
  final TransactionDetailsTitleKind kind;

  const _KnownTitle(this.kind);

  @override
  String resolve(BuildContext context) => kind.resolve(context);
}

final class _TextTitle extends TransactionDetailsTitle {
  final String text;

  const _TextTitle(this.text);

  @override
  String resolve(BuildContext context) => text;
}

/// The fixed notices the details can carry.
enum TransactionDetailsNoticeKind {
  broadcastWaiting,
  broadcastWaitExpired,
  payjoinSentWithout,
  swapDoNotUninstall,
  swapOpenWithin24h,
  swapChainPending,
  swapChainPaid,
  swapChainFailed;

  String resolve(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (this) {
      broadcastWaiting => loc.transactionBroadcastWaiting,
      broadcastWaitExpired => loc.transactionBroadcastWaitExpired,
      swapDoNotUninstall => loc.transactionSwapDoNotUninstall,
      swapOpenWithin24h => loc.transactionSwapOpenWithin24h,
      swapChainPending => loc.coreSwapsChainPending,
      swapChainPaid => loc.coreSwapsChainPaid,
      swapChainFailed => loc.coreSwapsChainFailed,
      payjoinSentWithout => loc.transactionPayjoinSentWithout,
    };
  }
}

/// A notice message: one of the fixed messages, or text the owner words.
sealed class TransactionDetailsNoticeText {
  const TransactionDetailsNoticeText();

  const factory TransactionDetailsNoticeText.kind(
    TransactionDetailsNoticeKind kind,
  ) = _KnownNotice;

  const factory TransactionDetailsNoticeText.text(String text) = _TextNotice;

  String resolve(BuildContext context);
}

final class _KnownNotice extends TransactionDetailsNoticeText {
  final TransactionDetailsNoticeKind kind;

  const _KnownNotice(this.kind);

  @override
  String resolve(BuildContext context) => kind.resolve(context);
}

final class _TextNotice extends TransactionDetailsNoticeText {
  final String text;

  const _TextNotice(this.text);

  @override
  String resolve(BuildContext context) => text;
}

/// What a fee sheet explains its amounts with.
enum TransactionDetailsFeeExplanation {
  payment,
  refund,
  payjoinContribution;

  String resolve(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (this) {
      payment => loc.txDetailsFeeExplanation,
      refund => loc.txDetailsRefundFeeExplanation,
      payjoinContribution => loc.transactionPayjoinFeeContributionExplanation,
    };
  }
}

/// The actions the details pin below their facts.
enum TransactionDetailsActionKind {
  retryRefund,
  retryClaim,
  addNote,
  retry,
  tryAgain,
  sendWithoutPayjoin,
  receiveWithoutPayjoin,
  accelerate,
  instantWithdrawal,
  viewStatus,
  viewReceipt,
  refreshRate,
  refreshingRate,
  reviewOrder,
  viewInvoice,
  claim,
  payoutDestination,
  cancelOrder,
  askAboutOrder;

  /// Whether this is the main action of the status page, filled above an
  /// outlined Details: reviewing an unpaid order, asking for its new price or
  /// claiming its bitcoin.
  bool get leadsStatus => switch (this) {
    reviewOrder || refreshRate || refreshingRate || claim => true,
    _ => false,
  };

  String resolve(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (this) {
      retryRefund => loc.txDetailsRetryRefund,
      retryClaim => loc.txDetailsRetryClaim,
      addNote => loc.transactionDetailAddNote,
      retry => loc.transactionDetailsRetry,
      tryAgain => loc.paymentStatusTryAgain,
      sendWithoutPayjoin => loc.transactionPayjoinSendWithout,
      receiveWithoutPayjoin => loc.receivePaymentNormally,
      accelerate => loc.transactionDetailAccelerate,
      instantWithdrawal => loc.transactionDetailInstantWithdrawal,
      viewStatus => loc.paymentStatusViewStatus,
      viewReceipt => loc.payViewReceipt,
      refreshRate => loc.paymentOrderRefreshRate,
      refreshingRate => loc.paymentOrderRefreshing,
      reviewOrder => loc.paymentOrderReview,
      viewInvoice => loc.paymentOrderViewInvoice,
      claim => loc.paymentOrderClaim,
      payoutDestination => loc.paymentOrderPayoutDestination,
      cancelOrder => loc.paymentOrderCancel,
      askAboutOrder => loc.txDetailsAskAboutOrder,
    };
  }
}

/// An amount the details show in a row or a fee line.
///
/// Both forms hide behind the app's amount privacy setting, exactly as the
/// hero does.
sealed class TransactionDetailsAmount {
  const TransactionDetailsAmount();

  /// Satoshis, shown in sats with their [sign]. [fiat] keeps the already
  /// formatted magnitude separate from its currency code.
  const factory TransactionDetailsAmount.sats(
    int sats, {
    BullAmountSign sign,
    ({String magnitude, String code})? fiat,
  }) = _SatsAmount;

  /// A fiat or exchange-currency amount followed by its [currency] code.
  const factory TransactionDetailsAmount.currency(num amount, String currency) =
      _CurrencyAmount;

  String resolve(BuildContext context);

  Widget valueWidget(
    BuildContext context, {
    TextStyle? style,
    TextAlign textAlign = TextAlign.end,
  }) {
    if (_amountsHidden(context)) {
      return Text(resolve(context), style: style, textAlign: textAlign);
    }
    return BullAmountText(
      amount: magnitude(context),
      unit: unit,
      style: style,
      textAlign: textAlign,
      semanticsLabel: resolve(context),
    );
  }

  String magnitude(BuildContext context);
  String get unit;

  /// The fiat equivalent shown under the amount, or null when there is none
  /// or amounts are hidden.
  String? resolveFiat(BuildContext context) => switch (fiatQuote(context)) {
    (:final magnitude, :final code) => '$magnitude $code',
    null => null,
  };

  ({String magnitude, String code})? fiatQuote(BuildContext context) => null;

  Widget? fiatWidget(BuildContext context) => switch (fiatQuote(context)) {
    (:final magnitude, :final code) => BullAmountText(
      amount: magnitude,
      unit: code,
      textAlign: TextAlign.end,
    ),
    null => null,
  };
}

bool _amountsHidden(BuildContext context) {
  final snapshot = BullAmountScope.maybeOf(context)?.snapshot;
  return snapshot == null || !snapshot.isReady || snapshot.hideAmounts;
}

final class _SatsAmount extends TransactionDetailsAmount {
  final int sats;
  final BullAmountSign sign;
  final ({String magnitude, String code})? fiat;

  const _SatsAmount(this.sats, {this.sign = BullAmountSign.none, this.fiat});

  @override
  ({String magnitude, String code})? fiatQuote(BuildContext context) =>
      _amountsHidden(context) ? null : fiat;

  @override
  String get unit => BitcoinUnit.sats.code;

  @override
  String magnitude(BuildContext context) => bullSignedAmount(
    bullSatsMagnitude(sats.abs(), BitcoinUnit.sats, bullDateLocale(context)),
    sign,
  );

  @override
  String resolve(BuildContext context) {
    if (_amountsHidden(context)) {
      return '${TransactionsLocalizations.of(context).amountHidden} $unit';
    }
    return '${magnitude(context)} $unit';
  }
}

final class _CurrencyAmount extends TransactionDetailsAmount {
  final num amount;
  final String currency;

  const _CurrencyAmount(this.amount, this.currency);

  @override
  String get unit => currency;

  @override
  String magnitude(BuildContext context) =>
      bullFiatMagnitude(context, amount, currency);

  @override
  String resolve(BuildContext context) => _amountsHidden(context)
      ? '${TransactionsLocalizations.of(context).amountHidden} $currency'
      : '${magnitude(context)} $currency';
}
