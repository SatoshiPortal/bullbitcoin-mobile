import 'package:bull_payjoin/bull_payjoin.dart'
    show
        PayjoinReceiverSession,
        PayjoinSenderSession,
        PayjoinSession,
        PayjoinStatus;
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionPaymentChainWord,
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

  /// The networks a Boltz swap goes through, source first.
  final List<BullPaymentNetwork> route;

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
    this.route = const [],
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
    TransactionPaymentText? title,
    BullPayjoinTag? payjoin,
    List<BullPaymentNetwork> route = const [],
    TransactionPaymentText? explanation,
  }) {
    // While the funds come back, the amount that was meant to be paid is no
    // longer true; what came back shows once received.
    final amount =
        payment.selectedLeg == TransactionPaymentLeg.refund ||
            progress.refund != null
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
      title: title,
      payjoin: payjoin,
      route: route,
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
  if (progress.failedAt != null || phase == BullPaymentPhase.failed) {
    return TransactionPaymentText.word(TransactionPaymentWord.failed);
  }
  if (broadcastWording &&
      progress.currentState == BullPaymentStepState.broadcast) {
    return TransactionPaymentText.word(TransactionPaymentWord.pendingMempool);
  }
  return _current(progress);
}

/// [progress] with the statuses a stopped payment never reached replaced by what
/// happened instead: it failed and, when its funds return, the refund.
BullPaymentProgress _stopped(
  BullPaymentProgress progress,
  TransactionsLocalizations labels,
) {
  final failedAt = progress.failedAt;
  if (failedAt == null) return progress;
  final refunds = progress.refund != null;
  final exchange = progress.exchange;
  return progress.copyWith(
    steps: [
      ...progress.steps.take(failedAt),
      labels.paymentStatusFailed,
      if (refunds) ...[
        labels.paymentStatusRefundInProgress,
        labels.paymentStatusRefunded,
      ] else
        ...progress.steps.skip(failedAt + 1),
    ],
    exchange: !refunds || exchange == null
        ? null
        : BullExchangeScene(
            kind: exchange.kind,
            wallet: exchange.wallet,
            fiatBalance: exchange.fiatBalance,
            broadcastSteps: exchange.broadcastSteps,
            legs: [
              ...exchange.legs.take(failedAt + 1),
              BullExchangeLeg.payout,
              BullExchangeLeg.payout,
            ],
          ),
  );
}

/// What a swap that stopped, or may have, says; null while it goes on. [own] is
/// a swap between the user's wallets rather than a payment to someone.
(TransactionPaymentText, TransactionPaymentText)? _stoppedCaption(
  BullPaymentProgress progress, {
  required bool own,
}) {
  final (status, explanation) = switch (progress) {
    BullPaymentProgress(failedAt: _?, :final refund) => (
      own
          ? TransactionPaymentWord.swapFailed
          : TransactionPaymentWord.paymentFailed,
      switch (refund) {
        BullPaymentRefund.available => TransactionPaymentWord.refundPending,
        BullPaymentRefund.done => TransactionPaymentWord.refundDone,
        null => TransactionPaymentWord.fundsNeverLeft,
      },
    ),
    BullPaymentProgress(currentState: BullPaymentStepState.held) => (
      own
          ? TransactionPaymentWord.checkingSwap
          : TransactionPaymentWord.checkingPayment,
      own
          ? TransactionPaymentWord.checkingSwapDetails
          : TransactionPaymentWord.checkingPaymentDetails,
    ),
    _ => (null, null),
  };
  if (status == null || explanation == null) return null;
  return (
    TransactionPaymentText.word(status),
    TransactionPaymentText.word(explanation),
  );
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
  final progress = _stopped(
    orderSwapDetailsProgress(
      steps: steps,
      record: record,
      confirmed: confirmed,
    ),
    labels,
  );
  final phase = orderSwapDetailsPhase(record: record, confirmed: confirmed);
  final (status, explanation) = progress.failedAt == null
      ? (null, null)
      : _stoppedCaption(progress, own: record.destinationWalletId != null) ??
            (null, null);
  return TransactionPaymentAnimation._forPayment(
    payment: payment,
    labels: labels,
    network: BullPaymentNetwork.exchange,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress,
    status: status,
    explanation: explanation,
  );
}

TransactionPaymentAnimation _boltzSwap(
  Swap swap,
  TransactionsLocalizations labels, {
  required TransactionPaymentProjection payment,
  required bool confirmed,
  required WalletTransaction? observed,
}) => switch (swap) {
  LnReceiveSwap() => _lightningReceive(
    swap,
    labels,
    payment: payment,
    confirmed: confirmed,
  ),
  LnSendSwap() => _lightningSend(swap, labels, payment: payment),
  ChainSwap() => _chainSwap(swap, labels, payment: payment, observed: observed),
};

/// The networks of [type], source first.
List<BullPaymentNetwork> _swapNetworks(SwapType type) => switch (type) {
  SwapType.lightningToBitcoin => const [
    BullPaymentNetwork.lightning,
    BullPaymentNetwork.bitcoin,
  ],
  SwapType.lightningToLiquid => const [
    BullPaymentNetwork.lightning,
    BullPaymentNetwork.liquid,
  ],
  SwapType.liquidToLightning => const [
    BullPaymentNetwork.liquid,
    BullPaymentNetwork.lightning,
  ],
  SwapType.bitcoinToLightning => const [
    BullPaymentNetwork.bitcoin,
    BullPaymentNetwork.lightning,
  ],
  SwapType.liquidToBitcoin => const [
    BullPaymentNetwork.liquid,
    BullPaymentNetwork.bitcoin,
  ],
  SwapType.bitcoinToLiquid => const [
    BullPaymentNetwork.bitcoin,
    BullPaymentNetwork.liquid,
  ],
};

TransactionPaymentAnimation _lightningReceive(
  LnReceiveSwap swap,
  TransactionsLocalizations labels, {
  required TransactionPaymentProjection payment,
  required bool confirmed,
}) {
  final direct = swap.wasDirectPayment;
  final hasReceiveTxid = swap.receiveTxid?.isNotEmpty ?? false;
  final route = _swapNetworks(swap.type);
  final chain = route.last;
  final phase = receiveLightningPhase(
    status: swap.status,
    wasDirectPayment: direct,
    hasReceiveTxid: hasReceiveTxid,
    confirmed: confirmed,
  );
  final progress = _stopped(
    receiveLightningProgress(
      steps: direct
          ? [labels.paymentStatusIncoming, labels.txDetailsReceived]
          : [
              labels.paymentStatusBoltzLockup,
              labels.paymentStatusClaimBroadcast,
            ],
      status: swap.status,
      wasDirectPayment: direct,
      hasReceiveTxid: hasReceiveTxid,
      confirmed: confirmed,
    ),
    labels,
  );
  final (
    TransactionPaymentWord status,
    TransactionPaymentText explanation,
  ) = switch (phase) {
    BullPaymentPhase.success => (
      TransactionPaymentWord.paymentReceived,
      direct
          ? TransactionPaymentText.on(
              chain,
              TransactionPaymentChainWord.directConfirmed,
            )
          : const TransactionPaymentText.word(
              TransactionPaymentWord.fundsReceived,
            ),
    ),
    BullPaymentPhase.failed => (
      TransactionPaymentWord.paymentNotReceived,
      const TransactionPaymentText.word(
        TransactionPaymentWord.paymentNotReceivedDetails,
      ),
    ),
    _ when progress.currentState == BullPaymentStepState.waiting => (
      TransactionPaymentWord.waitingForPayment,
      const TransactionPaymentText.word(
        TransactionPaymentWord.waitingForPaymentDetails,
      ),
    ),
    _ => (
      TransactionPaymentWord.paymentIncoming,
      TransactionPaymentText.on(
        chain,
        direct
            ? TransactionPaymentChainWord.directConfirming
            : swap.nextAction == SwapAction.claim
            ? TransactionPaymentChainWord.claimReady
            : TransactionPaymentChainWord.swapConfirming,
      ),
    ),
  };
  return TransactionPaymentAnimation._forPayment(
    payment: payment,
    labels: labels,
    network: BullPaymentNetwork.lightning,
    direction: BullPaymentDirection.incoming,
    phase: phase,
    progress: progress,
    status: TransactionPaymentText.word(status),
    route: direct ? [chain] : route,
    explanation: explanation,
  );
}

TransactionPaymentAnimation _lightningSend(
  LnSendSwap swap,
  TransactionsLocalizations labels, {
  required TransactionPaymentProjection payment,
}) {
  final phase = boltzPaymentPhase(swap) ?? BullPaymentPhase.sending;
  final progress = _stopped(
    boltzPaymentProgress(
      steps: [
        labels.paymentStatusSendingLockup,
        labels.paymentStatusLockupSent,
        labels.paymentStatusInvoicePaid,
        labels.paymentStatusCompleted,
      ],
      swap: swap,
    ),
    labels,
  );
  final (status, explanation) =
      _stoppedCaption(progress, own: false) ??
      _words(switch (progress.completed) {
        _ when phase == BullPaymentPhase.success => (
          TransactionPaymentWord.paymentCompleted,
          TransactionPaymentWord.paymentCompletedDetails,
        ),
        0 => (
          TransactionPaymentWord.sendingPayment,
          TransactionPaymentWord.swapSending,
        ),
        1 => (
          TransactionPaymentWord.sendingPayment,
          TransactionPaymentWord.lightningWaitingPaid,
        ),
        _ => (
          TransactionPaymentWord.paymentSent,
          TransactionPaymentWord.lightningPaid,
        ),
      });
  return TransactionPaymentAnimation._forPayment(
    payment: payment,
    labels: labels,
    network: BullPaymentNetwork.lightning,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress,
    status: status,
    route: _swapNetworks(swap.type),
    explanation: explanation,
  );
}

(TransactionPaymentText, TransactionPaymentText) _words(_Caption caption) => (
  TransactionPaymentText.word(caption.$1),
  TransactionPaymentText.word(caption.$2),
);

/// A swap that pays a wallet of this app is a swap between the user's wallets;
/// any other pays someone on the other chain.
TransactionPaymentAnimation _chainSwap(
  ChainSwap swap,
  TransactionsLocalizations labels, {
  required TransactionPaymentProjection payment,
  required WalletTransaction? observed,
}) {
  final own = swapReceiveObservable(swap);
  final route = _swapNetworks(swap.type);
  final steps = [
    labels.paymentStatusSendingLockup,
    labels.paymentStatusLockupSent,
    labels.paymentStatusClaimable,
    labels.paymentStatusClaimBroadcast,
    if (own) labels.paymentStatusConfirmed,
  ];
  final phase = own
      ? swapTransitionPhase(
          swapId: swap.id,
          orderId: null,
          swap: swap,
          order: null,
          receiveTransaction: observed,
        )
      : boltzPaymentPhase(swap) ?? BullPaymentPhase.sending;
  final progress = _stopped(
    own
        ? swapTransitionProgress(
            swapId: swap.id,
            orderId: null,
            swap: swap,
            order: null,
            steps: steps,
            receiveTransaction: observed,
          )
        : boltzPaymentProgress(steps: steps, swap: swap),
    labels,
  );
  final (status, explanation) =
      _stoppedCaption(progress, own: own) ??
      (own
          ? _ownSwapCaption(progress, phase, route.last)
          : _chainPaymentCaption(progress, route.last));
  return TransactionPaymentAnimation._forPayment(
    payment: payment,
    labels: labels,
    network: BullPaymentNetwork.boltz,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress.copyWith(
      swapRoute: route.first == BullPaymentNetwork.bitcoin
          ? BullSwapRoute.bitcoinToLiquid
          : BullSwapRoute.liquidToBitcoin,
    ),
    status: status,
    title: own
        ? const TransactionPaymentText.word(TransactionPaymentWord.titleSwap)
        : null,
    route: route,
    explanation: explanation,
  );
}

(TransactionPaymentText, TransactionPaymentText) _ownSwapCaption(
  BullPaymentProgress progress,
  BullPaymentPhase phase,
  BullPaymentNetwork target,
) => switch (progress.completed) {
  _ when phase == BullPaymentPhase.success => (
    const TransactionPaymentText.word(TransactionPaymentWord.swapConfirmed),
    TransactionPaymentText.on(target, TransactionPaymentChainWord.swapSettled),
  ),
  0 => _words((
    TransactionPaymentWord.swapInProgress,
    TransactionPaymentWord.swapSending,
  )),
  1 => _words((
    TransactionPaymentWord.swapInProgress,
    TransactionPaymentWord.swapWaiting,
  )),
  2 => (
    const TransactionPaymentText.word(TransactionPaymentWord.swapInProgress),
    TransactionPaymentText.on(target, TransactionPaymentChainWord.claimReady),
  ),
  _ => (
    const TransactionPaymentText.word(TransactionPaymentWord.swapCompleted),
    TransactionPaymentText.on(target, TransactionPaymentChainWord.swapSettling),
  ),
};

(TransactionPaymentText, TransactionPaymentText) _chainPaymentCaption(
  BullPaymentProgress progress,
  BullPaymentNetwork target,
) => switch (progress.completed) {
  0 => _words((
    TransactionPaymentWord.sendingPayment,
    TransactionPaymentWord.swapSending,
  )),
  1 => _words((
    TransactionPaymentWord.sendingPayment,
    TransactionPaymentWord.chainSwapping,
  )),
  2 => (
    const TransactionPaymentText.word(TransactionPaymentWord.sendingPayment),
    TransactionPaymentText.on(target, TransactionPaymentChainWord.chainPaying),
  ),
  _ => _words((
    TransactionPaymentWord.paymentSent,
    TransactionPaymentWord.chainPaid,
  )),
};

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
