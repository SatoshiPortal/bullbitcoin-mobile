import 'package:bull_payjoin/bull_payjoin.dart'
    show
        PayjoinReceiverSession,
        PayjoinSenderSession,
        PayjoinSession,
        PayjoinStatus;
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionPaymentText,
        TransactionPaymentWord,
        TransactionsLocalizations;
import 'package:exchange/exchange.dart'
    show BuyOrder, Order, OrderPayinStatus, OrderType;
import 'package:primitives/primitives.dart' show ConvertAmount;
import 'package:swaps/swaps.dart';
import 'package:transactions/payment_status.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/entities/wallet_transaction.dart';
import 'package:transactions/src/domain/transaction_payment_projection.dart';
import 'package:transactions/src/domain/transaction_settlement.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';

/// What the payment status view plays for one transaction.
final class TransactionPaymentAnimation {
  final BullPaymentNetwork network;
  final BullPaymentDirection direction;
  final BullPaymentPhase phase;
  final BullPaymentProgress progress;

  /// Headline: the real status in words.
  final TransactionPaymentText status;

  /// Translated title replacing the direction's own, when the flow has its
  /// own name (an Exchange buy, sell or pay).
  final TransactionPaymentText? title;

  /// Payjoin tag of a Bitcoin payment, null when it does not use one.
  final BullPayjoinTag? payjoin;

  /// Localized context for the outcome, if there is any.
  final TransactionPaymentText? explanation;

  /// Magnitude to show in the payment scene, not the wallet's balance delta.
  final int? amountSat;
  final ({num value, String currency})? fiatAmount;
  final TransactionPaymentText? amountQualifier;

  /// Matched source-wallet refund credit, never the lockup.
  final int? refundCreditSat;

  /// An unfunded order can show its quoted amount without implying a debit.
  final bool amountIsFunded;

  const TransactionPaymentAnimation({
    required this.network,
    required this.direction,
    required this.phase,
    required this.progress,
    required this.status,
    this.title,
    this.payjoin,
    this.explanation,
    int? amountSat,
    this.fiatAmount,
    this.amountQualifier,
    int? refundCreditSat,
    bool amountIsActual = false,
    this.amountIsFunded = true,
  }) : amountSat =
           amountSat != null &&
               (amountSat > 0 || (amountSat == 0 && amountIsActual))
           ? amountSat
           : null,
       refundCreditSat = refundCreditSat != null && refundCreditSat >= 0
           ? refundCreditSat
           : null;

  /// Binds payment facts to the scene without changing its visual direction
  /// or using a confirmation as proof of an amount.
  factory TransactionPaymentAnimation._forPayment({
    required TransactionPaymentProjection payment,
    required TransactionsLocalizations labels,
    required BullPaymentNetwork network,
    required BullPaymentDirection direction,
    required BullPaymentPhase phase,
    required BullPaymentProgress progress,
    TransactionPaymentText? status,
    BullPayjoinTag? payjoin,
    TransactionPaymentText? explanation,
  }) {
    final amount = payment.selectedLeg == TransactionPaymentLeg.refund
        ? null
        : payment.amount;
    final sats = amount != null && amount.currency == 'sats'
        ? amount.magnitude.toInt()
        : null;
    final isEstimate = amount != null && payment.isEstimate;
    return TransactionPaymentAnimation(
      network: network,
      direction: direction,
      phase: phase,
      progress: progress,
      status: status ?? _status(progress, phase, labels),
      payjoin: payjoin,
      explanation: explanation,
      amountSat: sats,
      amountIsFunded: amount?.sign != DetailsSign.none,
      amountIsActual: !isEstimate,
      refundCreditSat: payment.refundTransaction?.amountSat,
      // An explanation already says where the payment stands.
      amountQualifier:
          explanation == null && isEstimate && sats != null && sats > 0
          ? switch (amount.qualifier) {
              DetailsQualifier.expectedCredit => TransactionPaymentText.word(
                TransactionPaymentWord.amountExpectedCredit,
              ),
              DetailsQualifier.destinationQuoteRefundPending =>
                TransactionPaymentText.word(
                  TransactionPaymentWord.destinationQuoteRefundPending,
                ),
              DetailsQualifier.requestExpired => TransactionPaymentText.word(
                TransactionPaymentWord.amountRequestedNotReceived,
              ),
              _ => TransactionPaymentText.word(
                TransactionPaymentWord.amountRequested,
              ),
            }
          : null,
    );
  }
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
/// [payinSent] marks a sell or pay payin this app has broadcast, before the
/// exchange reports it; [payjoinRequested] one signed and held by a payjoin
/// session, which names its first status.
TransactionPaymentAnimation? transactionPaymentAnimation(
  TransactionDetailsState state,
  TransactionsLocalizations labels, {
  WalletTransaction? settlement,
  bool payinSent = false,
  bool payjoinRequested = false,
}) {
  final transaction = state.transaction;
  if (transaction == null) return null;
  final payment = TransactionPaymentProjection(
    transaction,
    settlement: settlement,
    resolvedClaimSat: state.swapClaimedAmountSat,
    resolvedRefund: state.swapRefundTransaction,
  );
  final observed = settlementTargetOf(transaction)
      ?.matchingTransaction(settlement);
  final confirmed = observed?.isConfirmed ?? false;
  final orderSwap = transaction.orderSwap;
  if (orderSwap != null) {
    return _orderSwap(payment, labels, confirmed: confirmed);
  }
  final swap = transaction.swap;
  if (swap != null) {
    return _boltzSwap(
      swap,
      labels,
      payment: payment,
      confirmed: confirmed,
      observed: observed,
    );
  }
  final payjoin = transaction.payjoin;
  if (payjoin != null) {
    return _payjoin(
      transaction,
      payjoin,
      labels,
      payment: payment,
      confirmed: confirmed,
    );
  }
  final order = transaction.order;
  if (order is BuyOrder) {
    return _buy(order, labels, isExpiredUnfunded: payment.isExpiredUnfundedBuy);
  }
  if (order != null) {
    return _payinOrder(
      order,
      labels,
      payinSent: payinSent,
      payjoinRequested: payjoinRequested,
    );
  }
  final walletTransaction = transaction.walletTransaction;
  if (walletTransaction != null) {
    return walletTransaction.isBitcoin
        ? _bitcoinWallet(walletTransaction, labels)
        : _liquidWallet(walletTransaction, labels);
  }
  return null;
}

/// Whether the transaction holds an action only the Details view offers:
/// retrying or refunding a swap. The details are then shown first.
bool transactionHasPendingRecovery(Transaction? transaction) =>
    transaction?.swap?.requiresAction ?? false;

TransactionPaymentText _current(BullPaymentProgress progress) =>
    TransactionPaymentText.text(
      progress.steps[progress.completed.clamp(0, progress.steps.length - 1)],
    );

/// The status in words. [broadcastWording] names a broadcast status as waiting
/// in the mempool, which only fits a plain transaction.
TransactionPaymentText _status(
  BullPaymentProgress progress,
  BullPaymentPhase phase,
  TransactionsLocalizations labels, {
  bool broadcastWording = false,
}) {
  if (phase == BullPaymentPhase.success) {
    return TransactionPaymentText.text(progress.steps.last);
  }
  if (progress.refund == BullPaymentRefund.done) {
    return TransactionPaymentText.word(TransactionPaymentWord.refunded);
  }
  if (progress.refund == BullPaymentRefund.available) {
    return TransactionPaymentText.word(TransactionPaymentWord.refundInProgress);
  }
  if (progress.failedAt != null || phase == BullPaymentPhase.failed) {
    return TransactionPaymentText.word(TransactionPaymentWord.failed);
  }
  if (broadcastWording &&
      progress.currentState == BullPaymentStepState.broadcast) {
    return TransactionPaymentText.word(TransactionPaymentWord.pendingMempool);
  }
  return _current(progress);
}

/// A plain send opened before the wallet lists its transaction: signing until
/// [broadcast], and [late] once the wallet has looked for it in vain.
TransactionPaymentAnimation pendingSendAnimation(
  TransactionsLocalizations labels, {
  required bool isLiquid,
  required bool broadcast,
  required bool late,
  int? amountSat,
}) {
  if (!isLiquid) {
    return _bitcoinSend(
      labels,
      broadcast: broadcast,
      late: late,
      amountSat: amountSat,
    );
  }
  return TransactionPaymentAnimation(
    network: BullPaymentNetwork.liquid,
    direction: BullPaymentDirection.outgoing,
    phase: BullPaymentPhase.sending,
    // Each step in its own words: waiting until the broadcast returns, then in
    // the mempool until the wallet loads it.
    status: TransactionPaymentText.word(
      !broadcast
          ? TransactionPaymentWord.broadcastWaiting
          : late
          ? TransactionPaymentWord.broadcastWaitExpired
          : TransactionPaymentWord.pendingMempool,
    ),
    progress: directPaymentProgress(
      steps: [
        labels.paymentStatusSigning,
        labels.paymentStatusBroadcasted,
        labels.paymentStatusConfirmed,
      ],
      broadcast: broadcast,
      failed: false,
    ),
    amountSat: amountSat,
  );
}

/// The headline of a Bitcoin payment and the sentence under it.
typedef _Caption = (TransactionPaymentWord, TransactionPaymentWord);

TransactionPaymentAnimation _bitcoinSend(
  TransactionsLocalizations labels, {
  bool broadcast = true,
  bool late = false,
  bool confirmed = false,
  int? amountSat,
}) {
  final (status, explanation) = switch (broadcast) {
    false => (
      TransactionPaymentWord.sendingPayment,
      TransactionPaymentWord.sendingPaymentDetails,
    ),
    true when confirmed => (
      TransactionPaymentWord.paymentConfirmed,
      TransactionPaymentWord.paymentConfirmedDetails,
    ),
    true => (
      TransactionPaymentWord.paymentSent,
      late
          ? TransactionPaymentWord.paymentSentLate
          : TransactionPaymentWord.paymentSentDetails,
    ),
  };
  return TransactionPaymentAnimation(
    network: BullPaymentNetwork.bitcoin,
    direction: BullPaymentDirection.outgoing,
    phase: confirmed ? BullPaymentPhase.success : BullPaymentPhase.sending,
    progress: directPaymentProgress(
      steps: [
        labels.paymentStatusSending,
        labels.paymentStatusSent,
        labels.paymentStatusConfirmed,
      ],
      broadcast: broadcast,
      failed: false,
    ),
    status: TransactionPaymentText.word(status),
    explanation: TransactionPaymentText.word(explanation),
    amountSat: amountSat,
  );
}

TransactionPaymentAnimation _bitcoinWallet(
  WalletTransaction transaction,
  TransactionsLocalizations labels,
) {
  final confirmed = transaction.isConfirmed;
  if (!transaction.isIncoming) {
    return _bitcoinSend(
      labels,
      confirmed: confirmed,
      amountSat: transaction.amountSat,
    );
  }
  return TransactionPaymentAnimation(
    network: BullPaymentNetwork.bitcoin,
    direction: BullPaymentDirection.incoming,
    phase: receiveOnchainPhase(confirmed: confirmed),
    progress: receiveOnchainProgress(
      steps: [labels.paymentStatusIncoming, labels.paymentStatusConfirmed],
      confirmed: confirmed,
    ),
    status: TransactionPaymentText.word(
      confirmed
          ? TransactionPaymentWord.paymentReceived
          : TransactionPaymentWord.paymentIncoming,
    ),
    explanation: TransactionPaymentText.word(
      confirmed
          ? TransactionPaymentWord.paymentReceivedDetails
          : TransactionPaymentWord.paymentIncomingDetails,
    ),
    amountSat: transaction.amountSat,
  );
}

TransactionPaymentAnimation? _liquidWallet(
  WalletTransaction transaction,
  TransactionsLocalizations labels,
) {
  if (!transaction.isLiquid) return null;
  const network = BullPaymentNetwork.liquid;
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
  TransactionPaymentProjection payment,
  TransactionsLocalizations labels, {
  required bool confirmed,
}) {
  final record = payment.transaction?.orderSwap;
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
  return TransactionPaymentAnimation._forPayment(
    payment: payment,
    labels: labels,
    network: BullPaymentNetwork.exchange,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress,
  );
}

TransactionPaymentAnimation _boltzSwap(
  Swap swap,
  TransactionsLocalizations labels, {
  required TransactionPaymentProjection payment,
  required bool confirmed,
  required WalletTransaction? observed,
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
      return TransactionPaymentAnimation._forPayment(
        payment: payment,
        labels: labels,
        network: BullPaymentNetwork.lightning,
        direction: BullPaymentDirection.incoming,
        phase: phase,
        progress: progress,
      );
    case LnSendSwap():
      final steps = [
        labels.paymentStatusSendingLockup,
        labels.paymentStatusLockupSent,
        labels.paymentStatusInvoicePaid,
        labels.paymentStatusCompleted,
      ];
      return _boltzSend(swap, steps, labels, payment);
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
        return TransactionPaymentAnimation._forPayment(
          payment: payment,
          labels: labels,
          network: BullPaymentNetwork.boltz,
          direction: BullPaymentDirection.outgoing,
          phase: phase,
          progress: progress,
        );
      }
      final steps = [
        labels.paymentStatusSendingLockup,
        labels.paymentStatusLockupSent,
        labels.paymentStatusClaimable,
        labels.paymentStatusClaimBroadcast,
      ];
      return _boltzSend(swap, steps, labels, payment);
  }
}

TransactionPaymentAnimation _boltzSend(
  Swap swap,
  List<String> steps,
  TransactionsLocalizations labels,
  TransactionPaymentProjection payment,
) {
  final progress = boltzPaymentProgress(steps: steps, swap: swap);
  final phase = boltzPaymentPhase(swap) ?? BullPaymentPhase.sending;
  return TransactionPaymentAnimation._forPayment(
    payment: payment,
    labels: labels,
    network: BullPaymentNetwork.boltz,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress,
  );
}

/// A Payjoin is a Bitcoin payment whose first two statuses arrange it. That it
/// failed is known only once the regular transaction is on the network.
TransactionPaymentAnimation _payjoin(
  Transaction transaction,
  PayjoinSession payjoin,
  TransactionsLocalizations labels, {
  required TransactionPaymentProjection payment,
  required bool confirmed,
}) {
  final status = transaction.displayPayjoinStatus ?? payjoin.status;
  final paused =
      payjoin is PayjoinSenderSession &&
      payjoin.isOngoing &&
      payjoin.spendFailure != null;
  final incoming = payjoin is PayjoinReceiverSession;
  final steps = [
    labels.paymentStatusPayjoinSetup,
    switch (status) {
      PayjoinStatus.aborted => labels.paymentStatusPayjoinFailed,
      PayjoinStatus.proposed when paused => labels.paymentStatusPaused,
      _ => labels.paymentStatusPayjoinReady,
    },
    incoming ? labels.paymentStatusIncoming : labels.paymentStatusSent,
    labels.paymentStatusConfirmed,
  ];
  final (headline, explanation) = payjoin is PayjoinReceiverSession
      ? _payjoinReceiveCaption(
          status,
          confirmed: confirmed,
          hasOriginal: payjoin.hasOriginalTransaction,
        )
      : _payjoinSendCaption(status, confirmed: confirmed, paused: paused);
  return TransactionPaymentAnimation._forPayment(
    payment: payment,
    labels: labels,
    network: BullPaymentNetwork.bitcoin,
    direction: incoming
        ? BullPaymentDirection.incoming
        : BullPaymentDirection.outgoing,
    phase: incoming
        ? receivePayjoinPhase(status: status, confirmed: confirmed)
        : payjoinPaymentPhase(status, confirmed: confirmed),
    progress: payjoin is PayjoinReceiverSession
        ? receivePayjoinProgress(
            steps: steps,
            status: status,
            hasOriginal: payjoin.hasOriginalTransaction,
            hasProposal: payjoin.hasProposal,
            confirmed: confirmed,
          )
        : payjoinPaymentProgress(steps: steps, status: status, paused: paused),
    payjoin: switch (status) {
      PayjoinStatus.aborted => null,
      PayjoinStatus.completed => BullPayjoinTag.ready,
      PayjoinStatus.proposed when !paused => BullPayjoinTag.ready,
      _ => BullPayjoinTag.arranging,
    },
    status: TransactionPaymentText.word(headline),
    explanation: TransactionPaymentText.word(explanation),
  );
}

_Caption _payjoinSendCaption(
  PayjoinStatus status, {
  required bool confirmed,
  required bool paused,
}) => switch (status) {
  PayjoinStatus.completed || PayjoinStatus.aborted when confirmed => (
    TransactionPaymentWord.paymentConfirmed,
    TransactionPaymentWord.paymentConfirmedDetails,
  ),
  PayjoinStatus.completed => (
    TransactionPaymentWord.paymentSent,
    TransactionPaymentWord.paymentSentDetails,
  ),
  PayjoinStatus.aborted => (
    TransactionPaymentWord.paymentSent,
    TransactionPaymentWord.payjoinSendFailed,
  ),
  // The recipient may still broadcast the original: never say it was not sent.
  PayjoinStatus.expired => (
    TransactionPaymentWord.payjoinExpired,
    TransactionPaymentWord.payjoinSendExpired,
  ),
  _ when paused => (
    TransactionPaymentWord.paymentPaused,
    TransactionPaymentWord.paymentPausedDetails,
  ),
  PayjoinStatus.proposed => (
    TransactionPaymentWord.sendingPayment,
    TransactionPaymentWord.payjoinSendReady,
  ),
  PayjoinStatus.started || PayjoinStatus.requested => (
    TransactionPaymentWord.sendingPayment,
    TransactionPaymentWord.payjoinSendSetup,
  ),
};

_Caption _payjoinReceiveCaption(
  PayjoinStatus status, {
  required bool confirmed,
  required bool hasOriginal,
}) => switch (status) {
  PayjoinStatus.completed || PayjoinStatus.aborted when confirmed => (
    TransactionPaymentWord.paymentReceived,
    TransactionPaymentWord.paymentReceivedDetails,
  ),
  PayjoinStatus.completed => (
    TransactionPaymentWord.paymentIncoming,
    TransactionPaymentWord.paymentIncomingDetails,
  ),
  PayjoinStatus.aborted => (
    TransactionPaymentWord.paymentIncoming,
    TransactionPaymentWord.payjoinReceiveFailed,
  ),
  PayjoinStatus.expired => (
    TransactionPaymentWord.payjoinExpired,
    hasOriginal
        ? TransactionPaymentWord.payjoinReceiveExpired
        : TransactionPaymentWord.payjoinReceiveNoPayment,
  ),
  PayjoinStatus.proposed => (
    TransactionPaymentWord.receivingPayment,
    TransactionPaymentWord.payjoinReceiveReady,
  ),
  PayjoinStatus.started || PayjoinStatus.requested => (
    TransactionPaymentWord.receivingPayment,
    TransactionPaymentWord.payjoinReceiveSetup,
  ),
};

TransactionPaymentAnimation _buy(
  BuyOrder order,
  TransactionsLocalizations labels, {
  required bool isExpiredUnfunded,
}) {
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
  final showExpired = isExpiredUnfunded && phase == BullPaymentPhase.failed;
  final funded = _orderPayinObserved(order) || order.transactionId != null;
  final showUnfundedFiat =
      phase == BullPaymentPhase.failed && _orderPayinPending(order);
  return TransactionPaymentAnimation(
    network: BullPaymentNetwork.exchange,
    direction: BullPaymentDirection.incoming,
    phase: phase,
    progress: progress,
    status: showExpired
        ? TransactionPaymentText.word(TransactionPaymentWord.swapExpired)
        : _status(progress, phase, labels),
    title: TransactionPaymentText.word(TransactionPaymentWord.titleBuy),
    amountSat: showUnfundedFiat ? null : _orderDisplaySats(order),
    fiatAmount: showUnfundedFiat
        ? _positiveFiat(order.payinAmount, order.payinCurrency)
        : null,
    amountIsFunded: funded,
    amountQualifier: showExpired
        ? TransactionPaymentText.word(TransactionPaymentWord.notFundedExpired)
        : !funded && _orderPayinPending(order)
        ? TransactionPaymentText.word(TransactionPaymentWord.amountUnfunded)
        : null,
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
    fiatAmount: _orderDisplayFiat(order),
    amountIsFunded: _orderPayinObserved(order),
    amountQualifier: _orderPayinPending(order)
        ? TransactionPaymentText.word(TransactionPaymentWord.amountUnfunded)
        : null,
  );
}

/// A sell or a pay: the user's funds leave for the exchange, which then pays
/// the order out. Both legs are read from the order alone.
TransactionPaymentAnimation? _payinOrder(
  Order order,
  TransactionsLocalizations labels, {
  required bool payinSent,
  required bool payjoinRequested,
}) {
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
      // Signed already: the payjoin session negotiates, then broadcasts.
      payjoinRequested
          ? labels.transactionStatusPayjoinRequested
          : labels.paymentStatusSigning,
      labels.paymentStatusPayinBroadcast,
      labels.paymentStatusPayinConfirmed,
      last,
    ],
  };
  final progress = payinOrderPaymentProgress(
    steps: steps,
    order: order,
    payinSent: payinSent,
  );
  final phase = payinOrderPaymentPhase(order);
  return TransactionPaymentAnimation(
    network: BullPaymentNetwork.exchange,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress,
    status: _status(progress, phase, labels),
    title: kind == BullExchangeKind.sell
        ? TransactionPaymentText.word(TransactionPaymentWord.titleSell)
        : TransactionPaymentText.word(TransactionPaymentWord.titlePay),
    amountSat: wallet == null
        ? _orderDisplaySats(order)
        : _bitcoinPayinSats(order),
    fiatAmount: wallet == null ? _orderDisplayFiat(order) : null,
    amountIsFunded: payinSent || _orderPayinObserved(order),
    amountQualifier: !payinSent && _orderPayinPending(order)
        ? TransactionPaymentText.word(TransactionPaymentWord.amountUnfunded)
        : null,
  );
}

int? _orderDisplaySats(Order order) {
  final (value, unit) = orderAmountInDisplayUnit(
    order,
    order.orderType == OrderType.sell
        ? DetailsOrderLeg.payin
        : DetailsOrderLeg.payout,
  );
  return unit == 'sats' && value.isFinite && value > 0 ? value.toInt() : null;
}

({num value, String currency})? _orderDisplayFiat(Order order) {
  final (value, currency) = order.amountAndCurrencyToDisplay();
  return _positiveFiat(value, currency);
}

({num value, String currency})? _positiveFiat(num value, String currency) =>
    currency != 'sats' && currency.isNotEmpty && value.isFinite && value > 0
    ? (value: value, currency: currency)
    : null;

bool _orderPayinObserved(Order order) =>
    order.isPayoutCompleted ||
    switch (order.payinStatus) {
      OrderPayinStatus.completed ||
      OrderPayinStatus.awaitingConfirmation ||
      OrderPayinStatus.underReview => true,
      _ => false,
    };

bool _orderPayinPending(Order order) =>
    !order.isPayoutCompleted &&
    (order.payinStatus == OrderPayinStatus.awaitingPayment ||
        order.payinStatus == OrderPayinStatus.notStarted);

int? _bitcoinPayinSats(Order order) {
  final amount = order.payinAmount;
  return switch (order.payinCurrency) {
    'BTC' || 'LBTC' || 'L-BTC' when amount.isFinite && amount > 0 =>
      ConvertAmount.btcToSats(amount),
    _ => null,
  };
}
