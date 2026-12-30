import '../generated/l10n/transactions_localizations.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The sentences of the payment status scene that are not a step of its
/// progress: the headline, a flow's own title, the explanation and the
/// qualifier of the amount.
enum TransactionPaymentWord {
  refunded,
  refundInProgress,
  failed,
  pendingMempool,
  sendingPayment,
  sendingPaymentDetails,
  paymentSent,
  paymentSentLate,
  paymentConfirmed,
  receivingPayment,
  paymentIncoming,
  paymentReceived,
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
  swapSending,
  lightningWaitingPaid,
  lightningPaid,
  paymentCompleted,
  paymentCompletedDetails,
  waitingForPayment,
  waitingForPaymentDetails,
  fundsReceived,
  paymentNotReceived,
  paymentNotReceivedDetails,
  swapInProgress,
  swapWaiting,
  swapCompleted,
  swapConfirmed,
  chainSwapping,
  chainPaid,
  paymentFailed,
  swapFailed,
  fundsNeverLeft,
  refundPending,
  refundDone,
  checkingPayment,
  checkingPaymentDetails,
  checkingSwap,
  checkingSwapDetails,
  titleSwap,
  titleBuy,
  titleSell,
  titlePay,
  amountExpectedCredit,
  amountRequestedNotReceived,
  amountRequested,
  amountUnfunded;

  String resolve(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (this) {
      refunded => loc.paymentStatusRefunded,
      refundInProgress => loc.paymentStatusRefundInProgress,
      failed => loc.paymentStatusFailed,
      pendingMempool => loc.paymentStatusPendingMempool,
      sendingPayment => loc.paymentStatusSendingPayment,
      sendingPaymentDetails => loc.paymentStatusSendingPaymentDetails,
      paymentSent => loc.paymentStatusPaymentSent,
      paymentSentLate => loc.paymentStatusPaymentSentLate,
      paymentConfirmed => loc.paymentStatusPaymentConfirmed,
      receivingPayment => loc.paymentStatusReceivingPayment,
      paymentIncoming => loc.paymentStatusPaymentIncoming,
      paymentReceived => loc.paymentStatusPaymentReceived,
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
      titleSwap => loc.paymentTitleSwap,
      swapSending => loc.paymentStatusSwapSending,
      lightningWaitingPaid => loc.paymentStatusLightningWaitingPaid,
      lightningPaid => loc.paymentStatusLightningPaid,
      paymentCompleted => loc.paymentStatusPaymentCompleted,
      paymentCompletedDetails => loc.paymentStatusPaymentCompletedDetails,
      waitingForPayment => loc.paymentStatusWaitingForPayment,
      waitingForPaymentDetails => loc.paymentStatusWaitingForPaymentDetails,
      fundsReceived => loc.paymentStatusFundsReceived,
      paymentNotReceived => loc.paymentStatusPaymentNotReceived,
      paymentNotReceivedDetails => loc.paymentStatusPaymentNotReceivedDetails,
      swapInProgress => loc.paymentStatusSwapInProgress,
      swapWaiting => loc.paymentStatusSwapWaiting,
      swapCompleted => loc.paymentStatusSwapCompleted,
      swapConfirmed => loc.paymentStatusSwapConfirmed,
      chainSwapping => loc.paymentStatusChainSwapping,
      chainPaid => loc.paymentStatusChainPaid,
      paymentFailed => loc.paymentStatusPaymentFailed,
      swapFailed => loc.paymentStatusSwapFailed,
      fundsNeverLeft => loc.paymentStatusFundsNeverLeft,
      refundPending => loc.paymentStatusRefundPending,
      refundDone => loc.paymentStatusRefundDone,
      checkingPayment => loc.paymentStatusCheckingPayment,
      checkingPaymentDetails => loc.paymentStatusCheckingPaymentDetails,
      checkingSwap => loc.paymentStatusCheckingSwap,
      checkingSwapDetails => loc.paymentStatusCheckingSwapDetails,
      titleBuy => loc.paymentTitleBuy,
      titleSell => loc.paymentTitleSell,
      titlePay => loc.paymentTitlePay,
      amountExpectedCredit => loc.paymentAmountExpectedCredit,
      amountRequestedNotReceived => loc.paymentAmountRequestedNotReceived,
      amountRequested => loc.txDetailsRequested,
      amountUnfunded => loc.paymentAmountUnfunded,
    };
  }
}

/// The sentences of the payment status scene that name a chain.
enum TransactionPaymentChainWord {
  claimReady,
  serverLockupConfirming,
  swapSettling,
  swapSettled,
  chainPaying,
  swapConfirming,
  directConfirming,
  directConfirmed,
  paymentSentDetails,
  paymentIncomingDetails,
  paymentReceivedDetails;

  String resolve(BuildContext context, BullPaymentNetwork network) {
    final loc = TransactionsLocalizations.of(context);
    final name = transactionNetworkName(context, network);
    return switch (this) {
      claimReady => loc.paymentStatusClaimReady(name),
      serverLockupConfirming => loc.paymentStatusServerLockupConfirming(name),
      swapSettling => loc.paymentStatusSwapSettling(name),
      swapSettled => loc.paymentStatusSwapSettled(name),
      chainPaying => loc.paymentStatusChainPaying(name),
      swapConfirming => loc.paymentStatusSwapConfirming(name),
      directConfirming => loc.paymentStatusDirectConfirming(name),
      directConfirmed => loc.paymentStatusDirectConfirmed(name),
      paymentSentDetails => loc.paymentStatusPaymentSentDetails(name),
      paymentIncomingDetails => loc.paymentStatusPaymentIncomingDetails(name),
      paymentReceivedDetails => loc.paymentStatusPaymentReceivedDetails(name),
    };
  }
}

/// The name of a network a payment goes through.
String transactionNetworkName(
  BuildContext context,
  BullPaymentNetwork network,
) {
  final loc = TransactionsLocalizations.of(context);
  return switch (network) {
    BullPaymentNetwork.lightning => loc.transactionNetworkLightning,
    BullPaymentNetwork.liquid => loc.transactionNetworkLiquid,
    _ => loc.transactionNetworkBitcoin,
  };
}

/// [sats] in the user's own unit, hidden with every other amount.
String transactionBitcoinText(BuildContext context, int sats) {
  final preferences = BullAmountScope.maybeOf(context)?.snapshot;
  final unit = preferences?.unit ?? BitcoinUnit.btc;
  final amount =
      preferences == null || !preferences.isReady || preferences.hideAmounts
      ? TransactionsLocalizations.of(context).amountHidden
      : bullSatsMagnitude(sats, unit, bullDateLocale(context));
  return '$amount ${unit.code}';
}

/// A sentence of the payment status scene: one the page words, or the label
/// of a step of the progress, which the app still supplies.
sealed class TransactionPaymentText {
  const TransactionPaymentText();

  const factory TransactionPaymentText.word(TransactionPaymentWord word) =
      _PaymentWord;

  /// A sentence naming the chain it happens on.
  const factory TransactionPaymentText.on(
    BullPaymentNetwork network,
    TransactionPaymentChainWord word,
  ) = _PaymentChainWord;

  const factory TransactionPaymentText.text(String text) = _PaymentLabel;

  /// When the payout of a buy leaves with its batch.
  const factory TransactionPaymentText.scheduled(DateTime time) =
      _PayoutScheduled;

  /// Another bitcoin amount than a sell, or a [pay], asked for came in.
  const factory TransactionPaymentText.amountChanged({
    required int receivedSat,
    required int requestedSat,
    required bool pay,
  }) = _AmountChanged;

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

final class _PaymentChainWord extends TransactionPaymentText {
  final BullPaymentNetwork network;
  final TransactionPaymentChainWord word;

  const _PaymentChainWord(this.network, this.word);

  @override
  String resolve(BuildContext context) => word.resolve(context, network);

  @override
  bool operator ==(Object other) =>
      other is _PaymentChainWord &&
      other.network == network &&
      other.word == word;

  @override
  int get hashCode => Object.hash(network, word);

  @override
  String toString() => 'TransactionPaymentText.on($network, $word)';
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

final class _PayoutScheduled extends TransactionPaymentText {
  final DateTime time;

  const _PayoutScheduled(this.time);

  @override
  String resolve(BuildContext context) =>
      TransactionsLocalizations.of(context)
          .paymentOrderPayoutScheduled(bullTimeOfDay(context, time));

  @override
  bool operator ==(Object other) =>
      other is _PayoutScheduled && other.time == time;

  @override
  int get hashCode => time.hashCode;

  @override
  String toString() => 'TransactionPaymentText.scheduled($time)';
}

final class _AmountChanged extends TransactionPaymentText {
  final int receivedSat;
  final int requestedSat;
  final bool pay;

  const _AmountChanged({
    required this.receivedSat,
    required this.requestedSat,
    required this.pay,
  });

  @override
  String resolve(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    final received = transactionBitcoinText(context, receivedSat);
    final requested = transactionBitcoinText(context, requestedSat);
    return pay
        ? loc.paymentOrderPayAmountChanged(received, requested)
        : loc.paymentOrderSellAmountChanged(received, requested);
  }

  @override
  bool operator ==(Object other) =>
      other is _AmountChanged &&
      other.receivedSat == receivedSat &&
      other.requestedSat == requestedSat &&
      other.pay == pay;

  @override
  int get hashCode => Object.hash(receivedSat, requestedSat, pay);

  @override
  String toString() =>
      'TransactionPaymentText.amountChanged($receivedSat, $requestedSat)';
}
