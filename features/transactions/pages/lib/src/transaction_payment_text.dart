import '../generated/l10n/transactions_localizations.dart';

import 'package:bull_ui/bull_ui.dart';

/// The sentences of the payment status scene that are not a step of its
/// progress: the status headline, a flow's own title, the status's explanation and the qualifier of the amount.
enum TransactionPaymentWord {
  refunded,
  refundInProgress,
  failed,
  pendingMempool,
  broadcastWaiting,
  broadcastWaitExpired,
  swapExpired,
  sendingPayment,
  sendingPaymentDetails,
  paymentSent,
  paymentSentDetails,
  paymentSentLate,
  paymentConfirmed,
  paymentConfirmedDetails,
  receivingPayment,
  paymentIncoming,
  paymentIncomingDetails,
  paymentReceived,
  paymentReceivedDetails,
  payjoinSendSetup,
  payjoinSendReady,
  payjoinSendFailed,
  payjoinSendExpired,
  payjoinReceiveSetup,
  payjoinReceiveReady,
  payjoinReceiveFailed,
  payjoinReceiveExpired,
  payjoinReceiveNoPayment,
  payjoinExpired,
  paymentPaused,
  paymentPausedDetails,
  titleBuy,
  titleSell,
  titlePay,
  amountExpectedCredit,
  destinationQuoteRefundPending,
  amountRequestedNotReceived,
  amountRequested,
  notFundedExpired,
  amountUnfunded;

  String resolve(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (this) {
      refunded => loc.paymentStatusRefunded,
      refundInProgress => loc.paymentStatusRefundInProgress,
      failed => loc.paymentStatusFailed,
      pendingMempool => loc.paymentStatusPendingMempool,
      broadcastWaiting => loc.transactionBroadcastWaiting,
      broadcastWaitExpired => loc.transactionBroadcastWaitExpired,
      swapExpired => loc.coreSwapsStatusExpired,
      sendingPayment => loc.paymentStatusSendingPayment,
      sendingPaymentDetails => loc.paymentStatusSendingPaymentDetails,
      paymentSent => loc.paymentStatusPaymentSent,
      paymentSentDetails => loc.paymentStatusPaymentSentDetails,
      paymentSentLate => loc.paymentStatusPaymentSentLate,
      paymentConfirmed => loc.paymentStatusPaymentConfirmed,
      paymentConfirmedDetails => loc.paymentStatusPaymentConfirmedDetails,
      receivingPayment => loc.paymentStatusReceivingPayment,
      paymentIncoming => loc.paymentStatusPaymentIncoming,
      paymentIncomingDetails => loc.paymentStatusPaymentIncomingDetails,
      paymentReceived => loc.paymentStatusPaymentReceived,
      paymentReceivedDetails => loc.paymentStatusPaymentReceivedDetails,
      payjoinSendSetup => loc.paymentStatusPayjoinSendSetup,
      payjoinSendReady => loc.paymentStatusPayjoinSendReady,
      payjoinSendFailed => loc.paymentStatusPayjoinSendFailed,
      payjoinSendExpired => loc.paymentStatusPayjoinSendExpired,
      payjoinReceiveSetup => loc.paymentStatusPayjoinReceiveSetup,
      payjoinReceiveReady => loc.paymentStatusPayjoinReceiveReady,
      payjoinReceiveFailed => loc.paymentStatusPayjoinReceiveFailed,
      payjoinReceiveExpired => loc.paymentStatusPayjoinReceiveExpired,
      payjoinReceiveNoPayment => loc.receivePayjoinExpiredNoPayment,
      payjoinExpired => loc.paymentStatusPayjoinExpired,
      paymentPaused => loc.paymentStatusPaymentPaused,
      paymentPausedDetails => loc.paymentStatusPaymentPausedDetails,
      titleBuy => loc.paymentTitleBuy,
      titleSell => loc.paymentTitleSell,
      titlePay => loc.paymentTitlePay,
      amountExpectedCredit => loc.paymentAmountExpectedCredit,
      destinationQuoteRefundPending =>
        loc.txDetailsDestinationQuoteRefundPending,
      amountRequestedNotReceived => loc.paymentAmountRequestedNotReceived,
      amountRequested => loc.txDetailsRequested,
      notFundedExpired => loc.txDetailsNotFundedExpired,
      amountUnfunded => loc.paymentAmountUnfunded,
    };
  }
}

/// A sentence of the payment status scene: one the page words, or the label
/// of a step of the progress, which the app still supplies.
sealed class TransactionPaymentText {
  const TransactionPaymentText();

  const factory TransactionPaymentText.word(TransactionPaymentWord word) =
      _PaymentWord;

  const factory TransactionPaymentText.text(String text) = _PaymentLabel;

  String resolve(BuildContext context);
}

final class _PaymentWord extends TransactionPaymentText {
  final TransactionPaymentWord word;

  const _PaymentWord(this.word);

  @override
  String resolve(BuildContext context) => word.resolve(context);

  @override
  bool operator ==(Object other) => other is _PaymentWord && other.word == word;

  @override
  int get hashCode => word.hashCode;

  @override
  String toString() => 'TransactionPaymentText.word($word)';
}

final class _PaymentLabel extends TransactionPaymentText {
  final String text;

  const _PaymentLabel(this.text);

  @override
  String resolve(BuildContext context) => text;

  @override
  bool operator ==(Object other) =>
      other is _PaymentLabel && other.text == text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => 'TransactionPaymentText.text($text)';
}
