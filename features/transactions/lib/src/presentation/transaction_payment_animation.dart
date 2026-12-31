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
import 'package:exchange/exchange.dart' show Order, OrderPayinStatus;
import 'package:swaps/swaps.dart';
import 'package:transactions/payment_status.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/entities/wallet_transaction.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:transactions/src/domain/transaction_payment_projection.dart';
import 'package:transactions/src/domain/transaction_settlement.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/exchange_order_animation.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';

/// What the payment status view plays for one transaction.
final class TransactionPaymentAnimation {
  final BullPaymentNetwork network;
  final BullPaymentDirection direction;
  final BullPaymentPhase phase;
  final BullPaymentProgress progress;

  /// Headline: the real status in words.
  final TransactionPaymentText status;

  /// Where the payout of an order stands, under the headline.
  final TransactionPaymentText? statusLine;

  /// Where a buy, sell or pay order stands, null for any other payment.
  final ExchangeOrderStage? orderStage;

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

  /// What an order is worth in fiat, never today's price of its bitcoin.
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
    this.statusLine,
    this.orderStage,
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
              DetailsQualifier.toReceive => TransactionPaymentText.word(
                TransactionPaymentWord.amountToReceive,
              ),
              DetailsQualifier.notReceived => TransactionPaymentText.word(
                TransactionPaymentWord.amountNotReceived,
              ),
              _ => null,
            }
          : null,
    );
  }
}

/// Maps the transaction on screen to its payment animation, or null when it has
/// none (Ark movements, fiat-only orders with no dedicated scene, legacy items,
/// a transaction still loading): the screen then shows the details alone.
///
/// A transaction can hold several records; the first that applies wins: order
/// swap, Boltz swap, buy, sell or pay order, Payjoin, any other order, wallet
/// transaction. [settlement] is the observed settlement transaction (see
/// [settlementTargetOf]); only a confirmed observation of that exact
/// transaction completes the last status.
///
/// [paying], [payinSent] and [payjoinRequested] tell what this app does for an
/// order before the exchange reports it, see [exchangeOrderAnimation].
TransactionPaymentAnimation? transactionPaymentAnimation(
  TransactionDetailsState state,
  TransactionsLocalizations labels, {
  WalletTransaction? settlement,
  bool paying = false,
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
  final exchange = exchangeOrderAnimation(
    payment,
    labels,
    paying: paying,
    payinSent: payinSent,
    payjoinRequested: payjoinRequested,
    notRefreshable: state.failure is TransactionOrderNotRefreshableFailure,
  );
  if (exchange != null) return exchange;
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
  if (order != null) return _genericOrder(order, labels);
  final walletTransaction = transaction.walletTransaction;
  if (walletTransaction != null) {
    return _directWallet(walletTransaction, labels);
  }
  return null;
}

/// The title of the status page of [swap], such as "Sending payment…", for the
/// notices that lead to it.
String swapPaymentTitle(BuildContext context, Swap swap) => _boltzSwap(
  swap,
  context.loc,
  payment: TransactionPaymentProjection(Transaction(swap: swap)),
  confirmed: false,
  observed: null,
).status.resolve(context);

TransactionPaymentText _current(BullPaymentProgress progress) =>
    TransactionPaymentText.text(
      progress.steps[progress.completed.clamp(0, progress.steps.length - 1)],
    );

/// The status in words.
TransactionPaymentText _status(
  BullPaymentProgress progress,
  BullPaymentPhase phase,
  TransactionsLocalizations labels,
) {
  if (phase == BullPaymentPhase.success) {
    return TransactionPaymentText.text(progress.steps.last);
  }
  if (progress.failedAt != null || phase == BullPaymentPhase.failed) {
    return TransactionPaymentText.word(TransactionPaymentWord.failed);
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
}) => _directSend(
  labels,
  network: isLiquid ? BullPaymentNetwork.liquid : BullPaymentNetwork.bitcoin,
  broadcast: broadcast,
  late: late,
  amountSat: amountSat,
);

/// A headline and the sentence under it.
typedef _Caption = (TransactionPaymentWord, TransactionPaymentWord);

/// A plain Bitcoin or Liquid send.
TransactionPaymentAnimation _directSend(
  TransactionsLocalizations labels, {
  required BullPaymentNetwork network,
  bool broadcast = true,
  bool late = false,
  bool confirmed = false,
  int? amountSat,
}) {
  final (
    TransactionPaymentWord status,
    TransactionPaymentText explanation,
  ) = switch (broadcast) {
    false => (
      TransactionPaymentWord.sendingPayment,
      const TransactionPaymentText.word(
        TransactionPaymentWord.sendingPaymentDetails,
      ),
    ),
    true when confirmed => (
      TransactionPaymentWord.paymentConfirmed,
      TransactionPaymentText.on(
        network,
        TransactionPaymentChainWord.directConfirmed,
      ),
    ),
    true => (
      TransactionPaymentWord.paymentSent,
      late
          ? const TransactionPaymentText.word(
              TransactionPaymentWord.paymentSentLate,
            )
          : TransactionPaymentText.on(
              network,
              TransactionPaymentChainWord.paymentSentDetails,
            ),
    ),
  };
  return TransactionPaymentAnimation(
    network: network,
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
    explanation: explanation,
    amountSat: amountSat,
  );
}

TransactionPaymentAnimation? _directWallet(
  WalletTransaction transaction,
  TransactionsLocalizations labels,
) {
  if (!transaction.isBitcoin && !transaction.isLiquid) return null;
  final network = transaction.isBitcoin
      ? BullPaymentNetwork.bitcoin
      : BullPaymentNetwork.liquid;
  final confirmed = transaction.isConfirmed;
  if (!transaction.isIncoming) {
    return _directSend(
      labels,
      network: network,
      confirmed: confirmed,
      amountSat: transaction.amountSat,
    );
  }
  return TransactionPaymentAnimation(
    network: network,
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
    explanation: TransactionPaymentText.on(
      network,
      confirmed
          ? TransactionPaymentChainWord.paymentReceivedDetails
          : TransactionPaymentChainWord.paymentIncomingDetails,
    ),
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
          ? _ownSwapCaption(
              progress,
              phase,
              route.last,
              serverLockupSeen: swap.serverLockupSeen,
            )
          : _chainPaymentCaption(
              progress,
              route.last,
              serverLockupSeen: swap.serverLockupSeen,
            ));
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
  BullPaymentNetwork target, {
  required bool serverLockupSeen,
}) => switch (progress.completed) {
  _ when phase == BullPaymentPhase.success => (
    const TransactionPaymentText.word(TransactionPaymentWord.swapConfirmed),
    TransactionPaymentText.on(target, TransactionPaymentChainWord.swapSettled),
  ),
  0 => _words((
    TransactionPaymentWord.swapInProgress,
    TransactionPaymentWord.swapSending,
  )),
  1 when serverLockupSeen => (
    const TransactionPaymentText.word(TransactionPaymentWord.swapInProgress),
    TransactionPaymentText.on(
      target,
      TransactionPaymentChainWord.serverLockupConfirming,
    ),
  ),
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
  BullPaymentNetwork target, {
  required bool serverLockupSeen,
}) => switch (progress.completed) {
  0 => _words((
    TransactionPaymentWord.sendingPayment,
    TransactionPaymentWord.swapSending,
  )),
  1 when serverLockupSeen => (
    const TransactionPaymentText.word(TransactionPaymentWord.sendingPayment),
    TransactionPaymentText.on(
      target,
      TransactionPaymentChainWord.serverLockupConfirming,
    ),
  ),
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
    explanation: explanation,
  );
}

(TransactionPaymentWord, TransactionPaymentText) _payjoinSendCaption(
  PayjoinStatus status, {
  required bool confirmed,
  required bool paused,
}) => switch (status) {
  PayjoinStatus.completed || PayjoinStatus.aborted when confirmed => (
    TransactionPaymentWord.paymentConfirmed,
    TransactionPaymentText.on(
      BullPaymentNetwork.bitcoin,
      TransactionPaymentChainWord.directConfirmed,
    ),
  ),
  PayjoinStatus.completed => (
    TransactionPaymentWord.paymentSent,
    TransactionPaymentText.on(
      BullPaymentNetwork.bitcoin,
      TransactionPaymentChainWord.paymentSentDetails,
    ),
  ),
  PayjoinStatus.aborted => (
    TransactionPaymentWord.paymentSent,
    TransactionPaymentText.word(TransactionPaymentWord.payjoinSendFailed),
  ),
  // The recipient may still broadcast the original: never say it was not sent.
  PayjoinStatus.expired => (
    TransactionPaymentWord.payjoinExpired,
    TransactionPaymentText.word(TransactionPaymentWord.payjoinSendExpired),
  ),
  _ when paused => (
    TransactionPaymentWord.paymentPaused,
    TransactionPaymentText.word(TransactionPaymentWord.paymentPausedDetails),
  ),
  PayjoinStatus.proposed => (
    TransactionPaymentWord.sendingPayment,
    TransactionPaymentText.word(TransactionPaymentWord.payjoinSendReady),
  ),
  PayjoinStatus.started || PayjoinStatus.requested => (
    TransactionPaymentWord.sendingPayment,
    TransactionPaymentText.word(TransactionPaymentWord.payjoinSendSetup),
  ),
};

(TransactionPaymentWord, TransactionPaymentText) _payjoinReceiveCaption(
  PayjoinStatus status, {
  required bool confirmed,
  required bool hasOriginal,
}) => switch (status) {
  PayjoinStatus.completed || PayjoinStatus.aborted when confirmed => (
    TransactionPaymentWord.paymentReceived,
    TransactionPaymentText.on(
      BullPaymentNetwork.bitcoin,
      TransactionPaymentChainWord.paymentReceivedDetails,
    ),
  ),
  PayjoinStatus.completed => (
    TransactionPaymentWord.paymentIncoming,
    TransactionPaymentText.on(
      BullPaymentNetwork.bitcoin,
      TransactionPaymentChainWord.paymentIncomingDetails,
    ),
  ),
  PayjoinStatus.aborted => (
    TransactionPaymentWord.paymentIncoming,
    TransactionPaymentText.word(TransactionPaymentWord.payjoinReceiveFailed),
  ),
  PayjoinStatus.expired => (
    TransactionPaymentWord.payjoinExpired,
    TransactionPaymentText.word(
      hasOriginal
          ? TransactionPaymentWord.payjoinReceiveExpired
          : TransactionPaymentWord.payjoinReceiveNoPayment,
    ),
  ),
  PayjoinStatus.proposed => (
    TransactionPaymentWord.receivingPayment,
    TransactionPaymentText.word(TransactionPaymentWord.payjoinReceiveReady),
  ),
  PayjoinStatus.started || PayjoinStatus.requested => (
    TransactionPaymentWord.receivingPayment,
    TransactionPaymentText.word(TransactionPaymentWord.payjoinReceiveSetup),
  ),
};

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
  final phase = genericOrderPaymentPhase(order);
  return TransactionPaymentAnimation(
    network: network,
    direction: BullPaymentDirection.outgoing,
    phase: phase,
    progress: progress,
    status: _status(progress, phase, labels),
    amountSat: _orderDisplaySats(order),
    fiatAmount: _orderDisplayFiat(order),
    amountIsFunded: _orderPayinObserved(order),
  );
}

int? _orderDisplaySats(Order order) {
  final (value, unit) = orderAmountInDisplayUnit(order, DetailsOrderLeg.payout);
  return unit == 'sats' && value.isFinite && value > 0 ? value.toInt() : null;
}

({num value, String currency})? _orderDisplayFiat(Order order) {
  final (value, currency) = order.amountAndCurrencyToDisplay();
  return currency != 'sats' &&
          currency.isNotEmpty &&
          value.isFinite &&
          value > 0
      ? (value: value, currency: currency)
      : null;
}

bool _orderPayinObserved(Order order) =>
    order.isPayoutCompleted ||
    switch (order.payinStatus) {
      OrderPayinStatus.completed ||
      OrderPayinStatus.awaitingConfirmation ||
      OrderPayinStatus.underReview => true,
      _ => false,
    };
