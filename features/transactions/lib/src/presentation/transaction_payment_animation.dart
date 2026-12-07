import 'package:bull_payjoin/bull_payjoin.dart'
    show PayjoinReceiverSession, PayjoinSession, PayjoinStatus;
import 'package:bull_ui/bull_ui.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart'
    show
        BuyOrder,
        BuyPayjoinWindow,
        Order,
        OrderPayjoinOutcome,
        OrderPayoutStatus;
import 'package:intl/intl.dart' show DateFormat;
import 'package:swaps/swaps.dart';
import 'package:transactions/payment_status.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/entities/wallet_transaction.dart';
import 'package:transactions/src/domain/transaction_settlement.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';

import '../../generated/l10n/transactions_localizations.dart';

/// What the payment status view plays for one transaction.
final class TransactionPaymentAnimation {
  final BullPaymentNetwork network;
  final BullPaymentDirection direction;
  final BullPaymentPhase phase;
  final BullPaymentProgress progress;

  /// Headline: the real status in words.
  final String status;

  /// Translated title replacing the direction's own, when the flow has its
  /// own name (an Exchange buy, sell or pay).
  final String? title;

  /// Localized label for the fallback chip.
  final String? fallbackChipLabel;

  /// Localized context for the outcome, if there is any.
  final String? explanation;

  /// Value to show in the payment scene, not the wallet's balance delta.
  final int? amountSat;

  const TransactionPaymentAnimation({
    required this.network,
    required this.direction,
    required this.phase,
    required this.progress,
    required this.status,
    this.title,
    this.fallbackChipLabel,
    this.explanation,
    int? amountSat,
  }) : amountSat = amountSat != null && amountSat > 0 ? amountSat : null;
}

/// Maps the transaction on screen to its payment animation, or null when it has
/// none (Ark movements, fiat-only orders with no dedicated scene, legacy items, a transaction still
/// loading): the screen then shows the details alone.
///
/// A transaction can hold several records; the first that applies wins: order
/// swap, Boltz swap, Payjoin, Buy order, sell or pay order, wallet
/// transaction. [settlement] is the observed settlement transaction (see
/// [settlementTargetOf]); only a confirmed observation of that exact
/// transaction completes the last status.
/// A Buy order is shown from its snapshot alone, never a fabricated watch.
TransactionPaymentAnimation? transactionPaymentAnimation(
  TransactionDetailsState state,
  TransactionsLocalizations labels, {
  WalletTransaction? settlement,
  String? dateLocale,
}) {
  final transaction = state.transaction;
  if (transaction == null) return null;
  final target = settlementTargetOf(transaction);
  // Only an observation of the very settlement transaction counts.
  final observed =
      target != null &&
          settlement != null &&
          settlement.walletId == target.walletId &&
          settlement.txId == target.txId
      ? settlement
      : null;
  final confirmed = observed?.isConfirmed ?? false;
  final orderSwap = transaction.orderSwap;
  if (orderSwap != null) {
    return _orderSwap(transaction, labels, confirmed: confirmed);
  }
  final swap = transaction.swap;
  if (swap != null) {
    final amount = swap.recovered
        ? state.swapClaimedAmountSat
        : transaction.swapDisplayAmountSat;
    return _boltzSwap(
      swap,
      labels,
      confirmed: confirmed,
      observed: observed,
      amountSat: amount,
    );
  }
  final payjoin = transaction.payjoin;
  if (payjoin != null) {
    return _payjoin(transaction, payjoin, labels, confirmed: confirmed);
  }
  final order = transaction.order;
  if (order is BuyOrder) return _buy(order, labels, dateLocale);
  if (order != null) return _payinOrder(order, labels);
  final walletTransaction = transaction.walletTransaction;
  if (walletTransaction != null) return _wallet(walletTransaction, labels);
  return null;
}

/// Whether the transaction holds an action the user can still take that the
/// Details view owns: retrying or refunding a swap, broadcasting the original
/// Payjoin transaction. The details are shown first so it stays reachable.
bool transactionHasPendingRecovery(Transaction? transaction) {
  if (transaction == null) return false;
  if (transaction.swap?.requiresAction ?? false) return true;
  return transaction.payjoin?.canManuallyBroadcastOriginalAt(clock.now()) ??
      false;
}

String _current(BullPaymentProgress progress) =>
    progress.steps[progress.completed.clamp(0, progress.steps.length - 1)];

/// The status in words. [broadcastWording] names a broadcast status as waiting
/// in the mempool, which only fits a plain transaction.
String _status(
  BullPaymentProgress progress,
  BullPaymentPhase phase,
  TransactionsLocalizations labels, {
  bool broadcastWording = false,
}) {
  if (phase == BullPaymentPhase.success) return progress.steps.last;
  if (progress.refund == BullPaymentRefund.done) {
    return labels.paymentStatusRefunded;
  }
  if (progress.refund == BullPaymentRefund.available) {
    return labels.paymentStatusRefundInProgress;
  }
  if (progress.failedAt != null || phase == BullPaymentPhase.failed) {
    return labels.paymentStatusFailed;
  }
  if (broadcastWording &&
      progress.currentState == BullPaymentStepState.broadcast) {
    return labels.paymentStatusPendingMempool;
  }
  return _current(progress);
}

BullPaymentNetwork? _chainNetwork(bool bitcoin, bool liquid) => bitcoin
    ? BullPaymentNetwork.bitcoin
    : liquid
    ? BullPaymentNetwork.liquid
    : null;

TransactionPaymentAnimation? _wallet(
  WalletTransaction transaction,
  TransactionsLocalizations labels,
) {
  final network = _chainNetwork(transaction.isBitcoin, transaction.isLiquid);
  if (network == null) return null;
  final confirmed = transaction.isConfirmed;
  if (transaction.isIncoming) {
    final steps = [
      labels.paymentStatusPaymentDetected,
      labels.paymentStatusReceivedConfirmed,
    ];
    final progress = receiveOnchainProgress(steps: steps, confirmed: confirmed);
    final phase = receiveOnchainPhase(confirmed: confirmed);
    return TransactionPaymentAnimation(
      network: network,
      direction: BullPaymentDirection.incoming,
      phase: phase,
      progress: progress,
      status: _status(progress, phase, labels, broadcastWording: true),
      amountSat: transaction.amountSat,
    );
  }
  final steps = [
    labels.paymentStatusSigning,
    labels.paymentStatusBroadcasted,
    labels.paymentStatusConfirmed,
  ];
  final progress = directPaymentProgress(
    steps: steps,
    broadcast: true,
    failed: false,
  );
  final phase = confirmed ? BullPaymentPhase.success : BullPaymentPhase.sending;
  return TransactionPaymentAnimation(
    network: network,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress,
    status: _status(progress, phase, labels, broadcastWording: true),
    amountSat: transaction.amountSat,
  );
}

TransactionPaymentAnimation? _orderSwap(
  Transaction transaction,
  TransactionsLocalizations labels, {
  required bool confirmed,
}) {
  final record = transaction.orderSwap;
  // A swap paid from outside the app starts with a payin this app never sees.
  if (record == null || record.sourceWalletId == null) return null;
  final observable = orderSwapPayoutObservable(record);
  final steps = [
    labels.paymentStatusSendingPayin,
    labels.paymentStatusPayinBroadcast,
    labels.paymentStatusPayoutInProgress,
    if (observable) ...[
      labels.paymentStatusPayoutBroadcast,
      labels.paymentStatusConfirmed,
    ] else
      labels.paymentStatusCompleted,
  ];
  final progress = orderSwapDetailsProgress(
    steps: steps,
    record: record,
    confirmed: confirmed,
  );
  final phase = orderSwapDetailsPhase(record: record, confirmed: confirmed);
  return TransactionPaymentAnimation(
    network: BullPaymentNetwork.exchange,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress,
    status: _status(progress, phase, labels),
    amountSat: record.order?.payoutAmountSat.toInt(),
  );
}

TransactionPaymentAnimation _boltzSwap(
  Swap swap,
  TransactionsLocalizations labels, {
  required bool confirmed,
  required WalletTransaction? observed,
  required int? amountSat,
}) {
  switch (swap) {
    case LnReceiveSwap():
      final direct = swap.wasDirectPayment;
      final hasReceiveTxid = swap.receiveTxid?.isNotEmpty ?? false;
      final steps = [
        direct
            ? labels.paymentStatusPaymentDetected
            : labels.paymentStatusBoltzLockup,
        if (!direct) labels.paymentStatusClaimBroadcast,
        direct
            ? labels.paymentStatusReceivedConfirmed
            : labels.paymentStatusCompleted,
      ];
      final progress = receiveLightningProgress(
        steps: steps,
        status: swap.status,
        wasDirectPayment: direct,
        hasReceiveTxid: hasReceiveTxid,
        confirmed: confirmed,
      );
      final phase = receiveLightningPhase(
        status: swap.status,
        wasDirectPayment: direct,
        hasReceiveTxid: hasReceiveTxid,
        confirmed: confirmed,
      );
      return TransactionPaymentAnimation(
        network: BullPaymentNetwork.lightning,
        direction: BullPaymentDirection.incoming,
        phase: phase,
        progress: progress,
        status: _status(progress, phase, labels),
        amountSat: observed?.amountSat,
      );
    case LnSendSwap():
      final steps = [
        labels.paymentStatusSendingLockup,
        labels.paymentStatusLockupSent,
        labels.paymentStatusInvoicePaid,
        labels.paymentStatusCompleted,
      ];
      return _boltzSend(swap, steps, labels, amountSat);
    case ChainSwap():
      if (swapReceiveObservable(swap)) {
        final steps = [
          labels.paymentStatusSendingLockup,
          labels.paymentStatusLockupSent,
          labels.paymentStatusClaimable,
          labels.paymentStatusClaimBroadcast,
          labels.paymentStatusConfirmed,
        ];
        final progress = swapTransitionProgress(
          swapId: swap.id,
          orderId: null,
          swap: swap,
          order: null,
          steps: steps,
          receiveTransaction: observed,
        );
        final phase = swapTransitionPhase(
          swapId: swap.id,
          orderId: null,
          swap: swap,
          order: null,
          receiveTransaction: observed,
        );
        return TransactionPaymentAnimation(
          network: BullPaymentNetwork.boltz,
          direction: BullPaymentDirection.outgoing,
          phase: phase,
          progress: progress,
          status: _status(progress, phase, labels),
          amountSat: amountSat,
        );
      }
      final steps = [
        labels.paymentStatusSendingLockup,
        labels.paymentStatusLockupSent,
        labels.paymentStatusClaimable,
        labels.paymentStatusClaimBroadcast,
      ];
      return _boltzSend(swap, steps, labels, amountSat);
  }
}

TransactionPaymentAnimation _boltzSend(
  Swap swap,
  List<String> steps,
  TransactionsLocalizations labels,
  int? amountSat,
) {
  final progress = boltzPaymentProgress(steps: steps, swap: swap);
  final phase = boltzPaymentPhase(swap) ?? BullPaymentPhase.sending;
  return TransactionPaymentAnimation(
    network: BullPaymentNetwork.boltz,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress,
    status: _status(progress, phase, labels),
    amountSat: amountSat,
  );
}

TransactionPaymentAnimation _payjoin(
  Transaction transaction,
  PayjoinSession payjoin,
  TransactionsLocalizations labels, {
  required bool confirmed,
}) {
  final status = transaction.displayPayjoinStatus ?? payjoin.status;
  if (payjoin is PayjoinReceiverSession) {
    final steps = [
      labels.paymentStatusOriginalReceived,
      labels.paymentStatusProposalSent,
      labels.paymentStatusPaymentDetected,
      labels.paymentStatusReceivedConfirmed,
    ];
    final progress = receivePayjoinProgress(
      steps: steps,
      status: status,
      hasOriginal: payjoin.hasOriginalTransaction,
      hasProposal: payjoin.hasProposal,
      confirmed: confirmed,
    );
    final phase = receivePayjoinPhase(status: status, confirmed: confirmed);
    final fellBack = status == PayjoinStatus.aborted;
    return TransactionPaymentAnimation(
      network: BullPaymentNetwork.payjoin,
      direction: BullPaymentDirection.incoming,
      phase: phase,
      progress: progress,
      status: _payjoinStatus(progress, phase, status, labels),
      fallbackChipLabel: fellBack ? labels.transactionPayjoinWithoutChip : null,
      explanation: fellBack
          ? labels.transactionPayjoinReceiveFallbackBroadcast
          : null,
      amountSat: payjoin.amountSat,
    );
  }
  final steps = [
    labels.paymentStatusRequested,
    labels.paymentStatusProposed,
    labels.paymentStatusBroadcasted,
    labels.paymentStatusConfirmed,
  ];
  final progress = payjoinPaymentProgress(steps: steps, status: status);
  final phase = payjoinPaymentPhase(status, confirmed: confirmed);
  final fellBack = status == PayjoinStatus.aborted;
  return TransactionPaymentAnimation(
    network: BullPaymentNetwork.payjoin,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress,
    status: _payjoinStatus(progress, phase, status, labels),
    fallbackChipLabel: fellBack ? labels.transactionPayjoinWithoutChip : null,
    explanation: fellBack ? labels.transactionPayjoinFallbackBroadcast : null,
    amountSat: payjoin.amountSat,
  );
}

String _payjoinStatus(
  BullPaymentProgress progress,
  BullPaymentPhase phase,
  PayjoinStatus status,
  TransactionsLocalizations labels,
) {
  if (status == PayjoinStatus.expired &&
      progress.currentState == BullPaymentStepState.held) {
    return labels.paymentStatusExpired;
  }
  return _status(progress, phase, labels, broadcastWording: true);
}

TransactionPaymentAnimation _buy(
  BuyOrder order,
  TransactionsLocalizations labels,
  String? dateLocale,
) {
  final lightning = buyPaymentNetwork(order) == BullPaymentNetwork.lightning;
  final steps = [
    labels.paymentStatusOrderPlaced,
    labels.paymentStatusBuyPayoutInProgress,
    if (!lightning) ...[
      labels.paymentStatusBuyPayoutBroadcast,
      labels.paymentStatusBuyPayoutSent,
    ] else
      labels.paymentStatusPaid,
  ];
  final progress = buyOrderPaymentProgress(steps: steps, order: order);
  final phase = buyOrderPaymentPhase(order);
  return TransactionPaymentAnimation(
    network: BullPaymentNetwork.exchange,
    direction: BullPaymentDirection.incoming,
    phase: phase,
    progress: progress,
    status: _status(progress, phase, labels),
    title: labels.paymentTitleBuy,
    explanation: _buyExplanation(order, phase, labels, dateLocale),
    amountSat: _orderDisplaySats(order),
  );
}

/// What the Buy success page used to say beside the status, now carried by the
/// status view: a failed payout points to support; otherwise, one line each for
/// a payout still scheduled for later and for the Payjoin outcome, in that
/// order. A cancelled or expired order says nothing more than its status.
String? _buyExplanation(
  BuyOrder order,
  BullPaymentPhase phase,
  TransactionsLocalizations labels,
  String? dateLocale,
) {
  if (order.payoutStatus == OrderPayoutStatus.failed) {
    return labels.transactionBuyPayoutFailed;
  }
  if (phase == BullPaymentPhase.failed) return null;
  final lines = [?_scheduledPayout(order, labels, dateLocale)];
  final payjoin = switch (order.payjoinOutcome) {
    OrderPayjoinOutcome.succeeded => labels.transactionBuyPayjoinSucceeded,
    // Past its window the payout goes out as an ordinary transaction, which
    // the exchange reports only once sent.
    OrderPayjoinOutcome.inProgress
        when order.isAwaitingPayjoinAt(clock.now()) =>
      labels.transactionBuyPayjoinInProgress,
    OrderPayjoinOutcome.plainSend => labels.transactionBuyPayjoinRegularSend,
    OrderPayjoinOutcome.inProgress ||
    OrderPayjoinOutcome.none ||
    OrderPayjoinOutcome.abandoned => null,
  };
  if (payjoin != null) lines.add(payjoin);
  return lines.isEmpty ? null : lines.join('\n');
}

/// When a payout still to come will be sent. Nothing once the payout was sent,
/// and nothing for a time already past: "will be sent" would be untrue and the
/// order's own status says where the payout stands.
String? _scheduledPayout(
  BuyOrder order,
  TransactionsLocalizations labels,
  String? dateLocale,
) {
  final scheduled = order.scheduledPayoutTime;
  if (scheduled == null ||
      order.payoutStatus == OrderPayoutStatus.completed ||
      order.transactionId != null ||
      !scheduled.isAfter(clock.now())) {
    return null;
  }
  final local = scheduled.toLocal();
  final today = clock.now().toLocal();
  final sameDay =
      local.year == today.year &&
      local.month == today.month &&
      local.day == today.day;
  // The time alone for today, the date and the time for any other day, as the
  // details table writes dates.
  return sameDay
      ? labels.transactionBuyPayoutScheduledAt(
          DateFormat.jm(dateLocale).format(local),
        )
      : labels.transactionBuyPayoutScheduledOn(
          DateFormat.yMMMd(dateLocale).add_jm().format(local),
        );
}

/// An order with no dedicated scene (funding, withdraw, reward, …) keeps the
/// generic network scene, or the details alone when both legs are fiat.
TransactionPaymentAnimation? _genericOrder(
  Order order,
  TransactionsLocalizations labels,
) {
  final network = genericOrderPaymentNetwork(order);
  if (network == null) return null;
  final steps = [
    labels.paymentStatusOrderPlaced,
    labels.paymentStatusPaymentDetected,
    labels.paymentStatusPayoutInProgress,
    network == BullPaymentNetwork.lightning
        ? labels.paymentStatusPaid
        : labels.paymentStatusCompleted,
  ];
  final progress = genericOrderPaymentProgress(steps: steps, order: order);
  final phase = payinOrderPaymentPhase(order);
  return TransactionPaymentAnimation(
    network: network,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress,
    status: _status(progress, phase, labels),
    amountSat: _orderDisplaySats(order),
  );
}

/// A sell or a pay: the user's funds leave for the exchange, which then pays
/// the order out. Both legs are read from the order alone.
TransactionPaymentAnimation? _payinOrder(
  Order order,
  TransactionsLocalizations labels,
) {
  final kind = payinOrderKind(order);
  if (kind == null) return _genericOrder(order, labels);
  final wallet = payinOrderWallet(order);
  // A sell credits a fiat balance, or is paid out to a bank account.
  final last = kind == BullExchangeKind.sell
      ? (order.isBalancePayout
            ? labels.paymentStatusFiatCredited
            : labels.paymentStatusPaid)
      : labels.paymentStatusRecipientPaid;
  final steps = switch (wallet) {
    BullExchangeWallet.lightning => [
      labels.paymentStatusPayingInvoice,
      labels.paymentStatusPayinReceived,
      last,
    ],
    null => [
      labels.paymentStatusOrderPlaced,
      labels.paymentStatusPayinReceived,
      last,
    ],
    _ => [
      labels.paymentStatusSigning,
      labels.paymentStatusPayinBroadcast,
      labels.paymentStatusPayinConfirmed,
      last,
    ],
  };
  final progress = payinOrderPaymentProgress(steps: steps, order: order);
  final phase = payinOrderPaymentPhase(order);
  return TransactionPaymentAnimation(
    network: BullPaymentNetwork.exchange,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress,
    status: _status(progress, phase, labels),
    title: kind == BullExchangeKind.sell
        ? labels.paymentTitleSell
        : labels.paymentTitlePay,
    amountSat: _orderDisplaySats(order),
  );
}

int? _orderDisplaySats(Order order) {
  final (value, unit) = order.amountAndCurrencyToDisplay();
  return unit == 'sats' && value.isFinite && value > 0 ? value.toInt() : null;
}
