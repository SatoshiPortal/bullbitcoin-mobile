import 'package:bolt11_decoder/bolt11_decoder.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:primitives/primitives.dart'
    show ConversionConstants, Network, calculatePercentage;
import 'package:swaps/src/domain/entities/pending_claim.dart';

part 'swap.freezed.dart';

enum SwapType {
  lightningToBitcoin,
  lightningToLiquid,
  liquidToLightning,
  bitcoinToLightning,
  liquidToBitcoin,
  bitcoinToLiquid,
}

extension SwapTypeX on SwapType {
  bool get isReverse =>
      this == SwapType.lightningToBitcoin || this == SwapType.lightningToLiquid;

  bool get isSubmarine =>
      this == SwapType.bitcoinToLightning || this == SwapType.liquidToLightning;

  bool get isChain =>
      this == SwapType.bitcoinToLiquid || this == SwapType.liquidToBitcoin;
}

/// Who runs the swap's other side. Each provider brings its own
/// [SwapResolver]; the watcher routes every swap to its provider's.
enum SwapProvider { boltz }

/// The resolution a swap's funds are waiting on. See [Swap.nextAction].
enum SwapAction { none, claim, refund, coopSign }

enum SwapStatus {
  pending,
  paid,
  claimable,
  refundable,
  canCoop,
  completed,
  refunded,
  expired,
  failed;

  /// Boltz gave up on the swap: it failed, expired, or Boltz refunded its
  /// own lockup. Any lockup of ours still needs refunding.
  bool get hasFailed =>
      this == SwapStatus.failed ||
      this == SwapStatus.expired ||
      this == SwapStatus.refunded;

  /// Done states: no further watcher action will ever run for this swap.
  bool get isTerminal =>
      this == SwapStatus.completed ||
      this == SwapStatus.refunded ||
      this == SwapStatus.expired ||
      this == SwapStatus.failed;
}

@freezed
abstract class SwapFees with _$SwapFees {
  const factory SwapFees({
    double? boltzPercent,
    int? boltzFee,
    int? lockupFee,
    int? claimFee,
    int? refundFee,
    int? serverNetworkFees,
  }) = _SwapFees;

  const SwapFees._();

  int totalFees(int? amount) {
    int total = 0;
    // Always use percentage-based calculation for Boltz fees to ensure proper rounding
    if (boltzPercent != null) {
      final boltzFee = boltzFeeFromPercent(amount ?? 0);
      total += boltzFee;
    } else if (boltzFee != null) {
      total += boltzFee!;
    }
    if (lockupFee != null) total += lockupFee!;
    // The user's spend of the locked output is one leg: a claim on success or
    // a refund on failure — never both. When the refund happened, its actual
    // fee replaces the claim estimate.
    if (refundFee != null) {
      total += refundFee!;
    } else if (claimFee != null) {
      total += claimFee!;
    }
    if (serverNetworkFees != null) total += serverNetworkFees!;
    return total;
  }

  int totalFeesMinusLockup(int? amount) {
    return totalFees(amount) - (lockupFee ?? 0);
  }

  int boltzFeeFromPercent(int amount) {
    if (boltzPercent == null) {
      return 0;
    }
    return ((amount * boltzPercent!) / 100).ceil();
  }

  double totalFeeAsPercentOfAmount(int amount) {
    final fees = totalFees(amount);
    return calculatePercentage(amount, fees);
  }

  int calculateSwapAmountFromReceivableAmount(int receivableAmount) {
    final claimFee = this.claimFee ?? 0;
    final serverNetworkFees = this.serverNetworkFees ?? 0;

    if (boltzPercent == null) {
      final boltzFee = this.boltzFee ?? 0;
      return receivableAmount + boltzFee + claimFee + serverNetworkFees;
    }

    final baseAmount = receivableAmount + claimFee + serverNetworkFees;
    final rate = 1.0 - (boltzPercent! / 100.0);

    int paymentAmount = (baseAmount / rate).ceil();

    int calculatedReceivable =
        paymentAmount -
        boltzFeeFromPercent(paymentAmount) -
        claimFee -
        serverNetworkFees;

    while (calculatedReceivable < receivableAmount) {
      paymentAmount++;
      calculatedReceivable =
          paymentAmount -
          boltzFeeFromPercent(paymentAmount) -
          claimFee -
          serverNetworkFees;
    }

    return paymentAmount;
  }
}

@freezed
sealed class Swap with _$Swap {
  const factory Swap.lnReceive({
    required String id,
    required int keyIndex,
    required SwapType type,
    required SwapStatus status,
    required Network network,
    required DateTime creationTime,
    required String receiveWalletId,
    required String invoice,
    String? receiveAddress,
    String? receiveTxid,
    @Default(false) bool wasDirectPayment,
    // Set once the preimage may have left the device: a claim was signed, or
    // a cooperative claim failed after the preimage went to Boltz. From then
    // on the swap is only claimed on the script path, also after the timeout.
    @Default(false) bool preimageSent,
    // Our signed claim, stored before it is broadcast and dropped once
    // [receiveTxid] is recorded: it is rebroadcast, never signed again.
    PendingClaim? pendingClaim,
    @Default(0) int refusedClaims,
    SwapFees? fees,
    int? expectedOnchainAmount,
    DateTime? completionTime,
    // Reconstructed by the restore/rescue flow rather than created in-app.
    //
    // For a recovered swap the following are NOT trustworthy — they aren't in
    // the Boltz restore response and weren't produced by our own creation flow
    // — so the UI hides them rather than show a guess:
    //  - the counterpart wallet: the send/receive side the user did NOT pick is
    //    a default-of-chain guess (rescue only asks for one wallet);
    //  - `fees.lockupFee`: the original on-chain lockup tx fee (paid on the old
    //    device, unknowable here);
    //  - `fees.serverNetworkFees`: Boltz's server miner fee from the original
    //    quote (only a *current* estimate is fetchable, not what was paid).
    //
    // What IS trustworthy: the locked amount, the actual received amount
    // (on-chain), the Boltz % service fee (the rate is stable, so we recompute
    // it from the live fees), the claim we performed + its fee, status, dates.
    // TODO: recover the uncertain fields accurately later — e.g. query Boltz
    // for the historical swap, and read the original lockup tx fee on-chain.
    @Default(false) bool recovered,
    @Default(SwapProvider.boltz) SwapProvider provider,
  }) = LnReceiveSwap;

  const factory Swap.lnSend({
    required String id,
    required int keyIndex,
    required SwapType type,
    required SwapStatus status,
    required Network network,
    required DateTime creationTime,
    required String sendWalletId,
    required String invoice,
    required String paymentAddress,
    required int paymentAmount,
    String? sendTxid,
    // Our signed lockup, stored before it is broadcast so a broadcast whose
    // outcome is unknown is settled by checking for (or rebroadcasting) this
    // exact transaction — never by building a second one. [pendingLockupTxid]
    // is known up front for Bitcoin; for Liquid it is learned on broadcast.
    String? pendingLockupTx,
    String? pendingLockupTxid,
    String? preimage,
    String? refundAddress,
    String? refundTxid,
    SwapFees? fees,
    DateTime? completionTime,
    @Default(false) bool recovered,
    @Default(SwapProvider.boltz) SwapProvider provider,
  }) = LnSendSwap;

  const factory Swap.chain({
    required String id,
    required int keyIndex,
    required SwapType type,
    required SwapStatus status,
    required Network network,
    required DateTime creationTime,
    required String sendWalletId,
    required String paymentAddress,
    required int paymentAmount,
    String? sendTxid,
    // Our signed lockup, stored before it is broadcast so a broadcast whose
    // outcome is unknown is settled by checking for (or rebroadcasting) this
    // exact transaction — never by building a second one. [pendingLockupTxid]
    // is known up front for Bitcoin; for Liquid it is learned on broadcast.
    String? pendingLockupTx,
    String? pendingLockupTxid,
    String? receiveWalletId,
    String? receiveAddress,
    String? receiveTxid,
    // Set once the preimage may have left the device: a claim was signed, or
    // a cooperative claim failed after the preimage went to Boltz. From then
    // on the swap is only claimed on the script path, also after the timeout.
    @Default(false) bool preimageSent,

    /// Boltz's own lockup has been seen, confirmed or not: the provider has
    /// done its part and the claim waits only on the chain.
    @Default(false) bool serverLockupSeen,
    // Our signed claim, stored before it is broadcast and dropped once
    // [receiveTxid] is recorded: it is rebroadcast, never signed again.
    PendingClaim? pendingClaim,
    @Default(0) int refusedClaims,
    String? refundAddress,
    String? refundTxid,
    SwapFees? fees,
    int? expectedOnchainAmount,
    DateTime? completionTime,
    @Default(false) bool recovered,
    @Default(SwapProvider.boltz) SwapProvider provider,
  }) = ChainSwap;

  const Swap._();

  bool get isLnReceiveSwap => this is LnReceiveSwap;
  bool get isLnSendSwap => this is LnSendSwap;
  bool get isChainSwap => this is ChainSwap;

  /// Whether this stored swap records a resolution we can trust: a
  /// terminal status alone is not enough when funds were locked — a proving
  /// txid (or a direct payment) must be behind it. [onChainRecoverable] is
  /// the provider's restore verdict that a lockup exists and is unresolved:
  /// it beats "no lockup recorded means nothing moved", which is false when
  /// the app died between broadcast and store.
  bool isLocallySettled({required bool onChainRecoverable}) => switch (status) {
    SwapStatus.completed => switch (this) {
      LnReceiveSwap(:final receiveTxid, :final wasDirectPayment) =>
        receiveTxid != null || wasDirectPayment,
      ChainSwap(:final receiveTxid, :final refundTxid) =>
        receiveTxid != null || refundTxid != null,
      // A submarine swap's proof is the paid invoice, not a txid of ours.
      LnSendSwap() => true,
    },
    SwapStatus.refunded => true,
    SwapStatus.expired || SwapStatus.failed => switch (this) {
      LnSendSwap(:final refundTxid, :final sendTxid) ||
      ChainSwap(
        :final refundTxid,
        :final sendTxid,
      ) => refundTxid != null || (sendTxid == null && !onChainRecoverable),
      LnReceiveSwap() => true,
    },
    SwapStatus.pending ||
    SwapStatus.paid ||
    SwapStatus.claimable ||
    SwapStatus.refundable ||
    SwapStatus.canCoop => false,
  };

  /// Nothing has moved for this swap: an invoice nobody paid yet, or a
  /// submarine or chain swap whose lockup we never sent, which can no longer
  /// happen. It is not a payment in progress.
  bool get isUnfunded =>
      status == SwapStatus.pending &&
      switch (this) {
        LnReceiveSwap() => true,
        LnSendSwap() || ChainSwap() => sendTxId == null && !hasPendingLockup,
      };

  /// Our signed lockup is stored but its broadcast is not yet confirmed.
  bool get hasPendingLockup => switch (this) {
    LnSendSwap(:final sendTxid, :final pendingLockupTx) ||
    ChainSwap(
      :final sendTxid,
      :final pendingLockupTx,
    ) => sendTxid == null && pendingLockupTx != null,
    LnReceiveSwap() => false,
  };

  /// What must happen next to the funds this swap holds. Funds locked with
  /// no claim or refund recorded must be claimed or refunded; Boltz never
  /// reports our own resolution, so only our recorded txids close a swap.
  /// Whose lockup it is decides which: Boltz's lockup (a reverse swap, the
  /// server side of a chain swap) is claimed; ours (a submarine swap, the
  /// user side of a chain swap) is refunded once the swap failed or
  /// expired. A refund broadcast before the timelock is refused and retried.
  /// Without a lockup nothing is held and nothing is done.
  SwapAction get nextAction => switch (this) {
    LnReceiveSwap(:final status, :final receiveTxid, :final wasDirectPayment) =>
      receiveTxid == null &&
              !wasDirectPayment &&
              (status == SwapStatus.claimable ||
                  status == SwapStatus.canCoop ||
                  status == SwapStatus.completed)
          ? SwapAction.claim
          : SwapAction.none,
    LnSendSwap(:final status, :final sendTxid, :final refundTxid) =>
      refundTxid != null
          ? SwapAction.none
          : status == SwapStatus.canCoop
          ? SwapAction.coopSign
          : status == SwapStatus.refundable ||
                sendTxid != null && status.hasFailed
          ? SwapAction.refund
          : SwapAction.none,
    ChainSwap(
      :final status,
      :final sendTxid,
      :final receiveTxid,
      :final refundTxid,
    ) =>
      receiveTxid != null || refundTxid != null
          ? SwapAction.none
          : status == SwapStatus.claimable ||
                status == SwapStatus.canCoop ||
                status == SwapStatus.completed
          ? SwapAction.claim
          : status == SwapStatus.refundable ||
                sendTxid != null && status.hasFailed
          ? SwapAction.refund
          : SwapAction.none,
  };

  /// The provider has reported its lockup only as unconfirmed, or not yet,
  /// while nothing of ours resolves the swap: a claim is tried against the
  /// user's own chain source rather than waiting on the provider to report
  /// the lockup confirmed.
  bool get awaitsServerLockupConfirmation => switch (this) {
    LnReceiveSwap(:final status, :final receiveTxid, :final wasDirectPayment) =>
      status == SwapStatus.paid && receiveTxid == null && !wasDirectPayment,
    ChainSwap(
      :final status,
      :final sendTxid,
      :final receiveTxid,
      :final refundTxid,
    ) =>
      status == SwapStatus.paid &&
          sendTxid != null &&
          receiveTxid == null &&
          refundTxid == null,
    LnSendSwap() => false,
  };

  /// Whether our lockup came back. Boltz also reports a swap as refunded when it
  /// takes back its own lockup: ours is then still to be refunded.
  bool get isRefundedToUs => switch (this) {
    LnSendSwap(:final refundTxid) || ChainSwap(:final refundTxid) =>
      refundTxid != null ||
          (status == SwapStatus.refunded && nextAction != SwapAction.refund),
    LnReceiveSwap() => false,
  };

  /// [status] as the user should read it. A swap that is refunded on the
  /// provider's side only still has our refund to come, and a Lightning payment
  /// to us that the provider took back never arrived.
  SwapStatus get shownStatus => switch (this) {
    _ when status != SwapStatus.refunded || isRefundedToUs => status,
    LnReceiveSwap() => SwapStatus.failed,
    LnSendSwap() || ChainSwap() => SwapStatus.refundable,
  };

  /// Our lockup is in while the swap still waits on the provider, with
  /// nothing of the provider's to claim. Should it never finish, only the
  /// script-path refund recovers the funds once the timelock passes; the
  /// chain itself refuses the refund until then, so attempting is safe. A
  /// swap whose provider lockup can be claimed or co-signed is never given up
  /// for a refund.
  bool awaitsTimeoutRefund(DateTime now) =>
      now.difference(creationTime) >= const Duration(hours: 24) &&
      switch (this) {
        LnSendSwap(:final status, :final sendTxid, :final refundTxid) =>
          status == SwapStatus.paid && sendTxid != null && refundTxid == null,
        ChainSwap(
          :final status,
          :final sendTxid,
          :final refundTxid,
          :final receiveTxid,
        ) =>
          status == SwapStatus.paid &&
              sendTxid != null &&
              refundTxid == null &&
              receiveTxid == null,
        LnReceiveSwap() => false,
      };

  /// Whether the provider may still be needed to finish this swap. Older
  /// swaps resolve without it (script-path claims and refunds over the
  /// user's own electrum), so they never pin the provider in place.
  bool mayStillNeedProvider(DateTime now) =>
      now.difference(creationTime) < const Duration(hours: 24);

  /// Signed claims of this swap a node refused before the engine offers the
  /// user a retry of their own.
  static const refusedClaimsBeforeUserRetry = 2;

  /// The engine claims and refunds on its own. The user is offered a claim
  /// retry only once nodes keep refusing the claims it signs, and a refund of
  /// any lockup of ours still to be refunded, whatever status the provider
  /// reports.
  bool get requiresAction =>
      nextAction == SwapAction.refund ||
      switch (this) {
        LnReceiveSwap(:final status, :final refusedClaims) ||
        ChainSwap(:final status, :final refusedClaims) =>
          status == SwapStatus.claimable &&
              refusedClaims >= refusedClaimsBeforeUserRetry,
        LnSendSwap(:final status) => status == SwapStatus.canCoop,
      };

  String? get txId => switch (this) {
    LnReceiveSwap(:final receiveTxid) => receiveTxid,
    LnSendSwap(:final sendTxid) => sendTxid,
    ChainSwap(:final sendTxid) => sendTxid,
  };

  @override
  String get id => switch (this) {
    LnReceiveSwap(:final id) => id,
    LnSendSwap(:final id) => id,
    ChainSwap(:final id) => id,
  };

  @override
  SwapType get type => switch (this) {
    LnReceiveSwap(:final type) => type,
    LnSendSwap(:final type) => type,
    ChainSwap(:final type) => type,
  };

  @override
  SwapStatus get status => switch (this) {
    LnReceiveSwap(:final status) => status,
    LnSendSwap(:final status) => status,
    ChainSwap(:final status) => status,
  };

  @override
  SwapFees? get fees => switch (this) {
    LnReceiveSwap(:final fees) => fees,
    LnSendSwap(:final fees) => fees,
    ChainSwap(:final fees) => fees,
  };

  int get amountSat => switch (this) {
    LnReceiveSwap(:final invoice) => invoiceAmountSat(invoice),
    LnSendSwap(:final invoice) => invoiceAmountSat(invoice),
    ChainSwap(:final paymentAmount) => paymentAmount,
  };

  // Restored/rescued LN swaps can carry an empty invoice (Boltz's restore
  // response doesn't return it), so parse defensively instead of crashing the
  // bolt11 bech32 decoder ("separator '1' at invalid position: -1").
  static int invoiceAmountSat(String invoice) {
    if (invoice.isEmpty) return 0;
    try {
      // Exact conversion without package:decimal — the BTC amount as a
      // rational, sats = numerator * 10^8 / denominator, truncated toward
      // zero exactly like the previous Decimal.toBigInt() call.
      final amount = Bolt11PaymentRequest(invoice).amount.toRational();
      return ((amount.numerator * ConversionConstants.satsAmountOfOneBitcoin) ~/
              amount.denominator)
          .toInt();
    } catch (_) {
      return 0;
    }
  }

  String? get sendTxId => switch (this) {
    LnReceiveSwap() => null,
    LnSendSwap(:final sendTxid) => sendTxid,
    ChainSwap(:final sendTxid) => sendTxid,
  };

  String? get receiveTxId => switch (this) {
    LnReceiveSwap(:final receiveTxid) => receiveTxid,
    LnSendSwap() => null,
    ChainSwap(:final receiveTxid) => receiveTxid,
  };

  String? get refundTxId => switch (this) {
    LnReceiveSwap() => null,
    LnSendSwap(:final refundTxid) => refundTxid,
    ChainSwap(:final refundTxid) => refundTxid,
  };

  String get walletId => switch (this) {
    LnReceiveSwap(:final receiveWalletId) => receiveWalletId,
    LnSendSwap(:final sendWalletId) => sendWalletId,
    ChainSwap(:final sendWalletId) => sendWalletId,
  };

  bool get swapRefunded =>
      status == SwapStatus.refunded ||
      (status == SwapStatus.completed &&
          ((this is ChainSwap && (this as ChainSwap).refundTxid != null) ||
              (this is LnSendSwap && (this as LnSendSwap).refundTxid != null)));

  bool get isChainSwapInternal =>
      this is ChainSwap && (this as ChainSwap).receiveWalletId != null;

  bool get swapCompleted => status == SwapStatus.completed;

  bool get isBitcoin =>
      [
        SwapType.bitcoinToLightning,
        SwapType.lightningToBitcoin,
      ].contains(type) ||
      (type == SwapType.liquidToBitcoin && isChainSwapInternal ||
          type == SwapType.bitcoinToLiquid && !isChainSwapInternal);

  bool get isLiquid => [
    SwapType.liquidToLightning,
    SwapType.lightningToLiquid,
    SwapType.liquidToBitcoin,
    SwapType.bitcoinToLiquid,
  ].contains(type);
  String? get receiveAddress => switch (this) {
    LnReceiveSwap(:final receiveAddress) => receiveAddress,
    ChainSwap(:final receiveAddress) => receiveAddress,
    _ => null,
  };

  int? get expectedOnchainAmountSat => switch (this) {
    LnReceiveSwap(:final expectedOnchainAmount) ||
    ChainSwap(:final expectedOnchainAmount) => expectedOnchainAmount,
    LnSendSwap() => null,
  };

  int? get receieveAmount => switch (this) {
    ChainSwap(
      :final paymentAmount,
      :final fees,
      :final expectedOnchainAmount,
    ) =>
      () {
        if (fees == null) return null;
        if (expectedOnchainAmount != null) {
          return expectedOnchainAmount - (fees.claimFee ?? 0);
        }
        final totalSwapFees = fees.totalFeesMinusLockup(paymentAmount);
        return paymentAmount - totalSwapFees;
      }(),
    LnSendSwap(:final paymentAmount, :final fees) => () {
      if (fees == null) return null;
      final totalSwapFees = fees.totalFeesMinusLockup(paymentAmount);
      return paymentAmount - totalSwapFees;
    }(),
    LnReceiveSwap(:final invoice, :final fees, :final expectedOnchainAmount) =>
      () {
        if (fees == null) return null;
        if (expectedOnchainAmount != null) {
          return expectedOnchainAmount - (fees.claimFee ?? 0);
        }
        final invoiceAmount = invoiceAmountSat(invoice);
        final totalFees = fees.totalFees(invoiceAmount);
        return invoiceAmount - totalFees;
      }(),
  };

  int? get sendAmount => switch (this) {
    ChainSwap(:final paymentAmount, :final fees) => () {
      if (fees == null) return null;
      return paymentAmount;
    }(),
    LnSendSwap(:final paymentAmount, :final fees) => () {
      if (fees == null) return null;
      return paymentAmount;
    }(),
    LnReceiveSwap(:final invoice) => invoiceAmountSat(invoice),
  };
}

extension SwapFeePercent on Swap {
  static const double highTotalFeePercent = 5.0;
  static const int highProviderFeePercent = 1;

  /// The provider's own fee, as a share of the amount, above which the user
  /// is warned before they decide.
  static const double providerFeeWarningPercent = 1.5;

  static bool isHighTotalFee({required int amountSat, required int feeSat}) =>
      feeSat * 100 > amountSat * highTotalFeePercent;

  static bool isHighProviderFee({
    required int amountSat,
    required int feeSat,
  }) => feeSat * 100 > amountSat * providerFeeWarningPercent;

  int? get totalFeesSat {
    final fees = this.fees;
    if (fees == null) return null;
    final amount = amountSat;
    final delivered = expectedOnchainAmountSat;
    if (delivered == null) return fees.totalFees(amount);
    final kept = amount > delivered ? amount - delivered : 0;
    final ownSpend = fees.refundFee ?? fees.claimFee ?? 0;
    return switch (this) {
      ChainSwap() => kept + (fees.lockupFee ?? 0) + ownSpend,
      LnReceiveSwap() || LnSendSwap() => kept + ownSpend,
    };
  }

  double getFeeAsPercentOfAmount() {
    final amount = amountSat;
    final totalFees = totalFeesSat;
    if (totalFees == null || amount == 0) return 0.0;
    return calculatePercentage(amount, totalFees);
  }

  bool showFeeWarning() {
    final totalFees = totalFeesSat;
    if (totalFees == null) return false;
    return isHighTotalFee(amountSat: amountSat, feeSat: totalFees);
  }

  double get providerFeePercent {
    final fee = fees?.boltzFee;
    final amount = amountSat;
    if (fee == null || amount == 0) return 0.0;
    return calculatePercentage(amount, fee);
  }

  bool get isProviderFeeHigh {
    final fee = fees?.boltzFee;
    if (fee == null) return false;
    return isHighProviderFee(amountSat: amountSat, feeSat: fee);
  }
}

class SwapLimits {
  final int min;
  final int max;

  const SwapLimits({required this.min, required this.max});

  bool accepts(int amountSat) => amountSat >= min && amountSat <= max;
}

class Invoice {
  final int sats;
  final bool isExpired;
  final String? magicBip21;
  final String? description;

  const Invoice({
    required this.sats,
    required this.isExpired,
    this.magicBip21,
    this.description,
  });
}
