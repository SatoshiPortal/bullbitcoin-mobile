import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';

import 'entities/transaction.dart';
import 'entities/wallet_transaction.dart';
import 'transaction_settlement.dart';

enum DetailsSign { credit, debit, none }

enum DetailsQualifier {
  /// Not received yet: the amount quoted for it.
  toReceive,
  received,

  /// The refund of a failed swap is still to come, shown on the amount that was
  /// to be received, or on the one that was sent.
  refundPendingToReceive,
  refundPendingSent,
  refunded,

  /// Asked for, with nothing moved yet: the status says the rest.
  requested,
  notReceived,
  expired,
}

enum TransactionPaymentLeg { source, destination, refund, unfunded }

/// A magnitude and an explicit direction, not a signed number. In particular,
/// a quote can describe the direction of a leg without recording a settlement.
typedef DetailsAmount = ({
  num magnitude,
  String currency,
  DetailsSign sign,
  DetailsQualifier? qualifier,
});

enum DetailsOrderLeg { payin, payout }

(num, String) orderAmountInDisplayUnit(Order order, DetailsOrderLeg leg) {
  final (amount, currency) = switch (leg) {
    DetailsOrderLeg.payin => (order.payinAmount, order.payinCurrency),
    DetailsOrderLeg.payout => (order.payoutAmount, order.payoutCurrency),
  };
  return switch (currency) {
    'BTC' || 'LBTC' || 'L-BTC' => (ConvertAmount.btcToSats(amount), 'sats'),
    _ => (amount, currency),
  };
}

enum DetailsFee {
  transaction,
  lockup,
  claim,
  refund,
  server,
  service,
  network,
  payjoinContribution,
  swap,
  adjustment,
}

typedef DetailsFeeAmount = ({DetailsFee fee, int sats});

final class TransactionFeeSummary {
  final List<DetailsFeeAmount> lines;
  final bool isEstimate;

  /// The provider's rate behind the service or swap line, in percent units.
  final double? serviceFeePercent;

  TransactionFeeSummary(
    List<DetailsFeeAmount> lines, {
    this.isEstimate = false,
    this.serviceFeePercent,
  }) : lines = List.unmodifiable(lines);

  int get totalSat => _totalFeeSat(lines);
}

/// Wallet-relative payment read model shared by Details and Status. An absent
/// amount is unknown, not zero. For an observed amount, [signedActualAmountSat]
/// is available independently of the localized qualifier used by a screen.
final class TransactionPaymentProjection {
  final Transaction? transaction;
  final WalletTransaction? settlement;
  final WalletTransaction? resolvedRefund;
  final int? resolvedClaimSat;

  const TransactionPaymentProjection(
    this.transaction, {
    this.settlement,
    this.resolvedRefund,
    this.resolvedClaimSat,
  });

  WalletTransaction? get _settlementCredit =>
      settlementTargetOf(transaction)?.matchingCredit(settlement);

  WalletTransaction? get _payjoinWalletTransaction {
    final tx = transaction;
    final session = tx?.payjoin;
    if (tx == null || session == null) return null;
    final candidate =
        tx.walletTransaction ??
        settlementTargetOf(tx)?.matchingTransaction(settlement);
    return candidate != null &&
            candidate.walletId == session.walletId &&
            candidate.isOutgoing == (session is PayjoinSenderSession)
        ? candidate
        : null;
  }

  WalletTransaction? get refundTransaction {
    if (!isRefund) return null;
    final target = settlementTargetOf(transaction);
    return target?.matchingCredit(resolvedRefund) ??
        _settlementCredit ??
        target?.matchingCredit(transaction?.walletTransaction);
  }

  bool get isInternalTransfer => switch (transaction?.swap) {
    ChainSwap(:final receiveWalletId) => receiveWalletId != null,
    _ =>
      transaction?.orderSwap?.sourceWalletId != null &&
          transaction?.orderSwap?.destinationWalletId != null,
  };

  TransactionPaymentLeg get selectedLeg {
    final tx = transaction;
    if (isRefund ||
        tx?.orderSwap?.localStatus == OrderSwapLocalStatus.refunded) {
      return TransactionPaymentLeg.refund;
    }
    if (isExpiredUnfundedBuy) return TransactionPaymentLeg.unfunded;
    if (tx?.swap case ChainSwap(:final receiveWalletId)) {
      return receiveWalletId == null
          ? TransactionPaymentLeg.source
          : TransactionPaymentLeg.destination;
    }
    if (tx?.orderSwap case final record?) {
      return record.sourceWalletId != null && record.destinationWalletId == null
          ? TransactionPaymentLeg.source
          : TransactionPaymentLeg.destination;
    }
    if (tx?.order != null) {
      return orderHeroLeg == DetailsOrderLeg.payin
          ? TransactionPaymentLeg.source
          : TransactionPaymentLeg.destination;
    }
    return tx?.isOutgoing == true
        ? TransactionPaymentLeg.source
        : TransactionPaymentLeg.destination;
  }

  /// Signed principal for the hero. Fees remain itemized separately, including
  /// the sender's fee share on a negotiated Payjoin.
  int? get signedActualAmountSat {
    final value = amount;
    if (value == null || value.currency != 'sats' || isEstimate) return null;
    return value.sign == DetailsSign.debit
        ? -value.magnitude.toInt()
        : value.magnitude.toInt();
  }

  bool get isEstimate {
    final value = amount;
    if (value == null) return false;
    return switch (value.qualifier) {
      DetailsQualifier.toReceive ||
      DetailsQualifier.refundPendingToReceive ||
      DetailsQualifier.requested ||
      DetailsQualifier.notReceived ||
      DetailsQualifier.expired => true,
      DetailsQualifier.refundPendingSent => _observedSourceDebit == null,
      _ => false,
    };
  }

  bool get isExpiredUnfundedBuy => switch (transaction?.order) {
    final BuyOrder order =>
      order.isExpired() &&
          transaction?.walletTransaction == null &&
          (order.payinStatus == OrderPayinStatus.awaitingPayment ||
              order.payinStatus == OrderPayinStatus.notStarted) &&
          order.payoutStatus == OrderPayoutStatus.notStarted,
    _ => false,
  };

  bool get canAccelerateBuy => switch (transaction?.order) {
    final BuyOrder order =>
      order.bitcoinAddress?.trim().isNotEmpty == true &&
          order.payoutMethod == OrderPaymentMethod.bitcoin &&
          order.payinStatus == OrderPayinStatus.completed &&
          (order.orderStatus == OrderStatus.inProgress ||
              order.orderStatus == OrderStatus.awaitingConfirmation) &&
          (order.payoutStatus == OrderPayoutStatus.notStarted ||
              order.payoutStatus == OrderPayoutStatus.inProgress ||
              order.payoutStatus == OrderPayoutStatus.scheduled) &&
          order.sentAt == null &&
          order.completedAt == null &&
          order.transactionId == null &&
          transaction?.walletTransaction == null,
    _ => false,
  };

  /// Whether a payout waiting for its batch can still leave before it.
  bool get canWithdrawInstantly => switch (transaction?.order) {
    BuyOrder(
      payoutStatus: OrderPayoutStatus.scheduled,
      :final scheduledPayoutTime?,
    ) =>
      canAccelerateBuy && scheduledPayoutTime.isAfter(clock.now()),
    _ => false,
  };

  /// Whether a purchase waits for the user to claim its Lightning voucher, with
  /// the code to do it.
  bool get canClaimVoucher => switch (transaction?.order) {
    BuyOrder(payoutStatus: OrderPayoutStatus.awaitingClaim, :final lnUrl?) =>
      lnUrl.isNotEmpty && !isVoucherExpired,
    _ => false,
  };

  bool get isVoucherExpired => switch (transaction?.order) {
    BuyOrder(:final lightningVoucherExpiresAt?) =>
      !lightningVoucherExpiresAt.isAfter(clock.now()),
    _ => false,
  };

  bool canAccelerateWallet({required bool isLocallySigned}) {
    final walletTx = transaction?.walletTransaction;
    return walletTx != null &&
        walletTx.isOutgoing &&
        !walletTx.isConfirmed &&
        walletTx.isRbf &&
        walletTx.isBitcoin &&
        isLocallySigned &&
        transaction?.isSwap != true;
  }

  DetailsOrderLeg get orderHeroLeg => switch (transaction?.order) {
    SellOrder() || WithdrawOrder() => DetailsOrderLeg.payin,
    BuyOrder() when isExpiredUnfundedBuy => DetailsOrderLeg.payin,
    _ => DetailsOrderLeg.payout,
  };

  /// Principal spent on the original lockup, excluding the wallet's mining fee.
  /// A rescued swap may not know the source amount.
  int? get sourceDebitSat {
    final swap = transaction?.swap;
    if (swap
        case ChainSwap(:final paymentAmount) ||
            LnSendSwap(:final paymentAmount)) {
      return _observedSourceDebit ?? _positive(paymentAmount);
    }
    final record = transaction?.orderSwap;
    if (record == null) return null;
    return _observedSourceDebit ??
        record.order?.payinAmountSat.toInt() ??
        (record.isInAmountFixed
                ? record.requestedAmountSat
                : record.quotedCounterpartAmountSat)
            ?.toInt();
  }

  /// The source wallet row on a chain transfer shows the total balance
  /// reduction. A refund sheet still describes its original lockup separately.
  int? get detailsSourceDebitSat {
    final swap = transaction?.swap;
    if (isRefund || (swap is! ChainSwap && !isInternalTransfer)) {
      return sourceDebitSat;
    }
    final principal = sourceDebitSat;
    final fee = _nonNegative(
      _sourceFundingTransaction?.feeSat ??
          (swap is ChainSwap ? swap.fees?.lockupFee : null),
    );
    return principal == null || fee == null ? null : principal + fee;
  }

  /// The reviewed confidential address is available on the live send route.
  /// History can recover only the standard address of an external Liquid output.
  String? recipientAddress({
    String? reviewedRecipient,
    String? reviewedWalletId,
    String? reviewedTxId,
  }) {
    final tx = transaction;
    final swap = tx?.swap;
    if (isRefund) {
      return refundTransaction?.toAddress ??
          switch (swap) {
            ChainSwap(:final refundAddress) ||
            LnSendSwap(:final refundAddress) => refundAddress,
            _ => null,
          };
    }
    if (swap is LnSendSwap) return null; // The recipient is the invoice.
    if (tx?.orderSwap != null) return tx?.orderSwapDestinationAddress;
    final walletTx = tx?.walletTransaction;
    final matchesReview =
        walletTx?.isOutgoing == true &&
        walletTx?.walletId == reviewedWalletId &&
        walletTx?.txId == reviewedTxId;
    if (swap case ChainSwap(:final receiveAddress, :final receiveWalletId)) {
      return receiveAddress ??
          (walletTx?.isIncoming == true && walletTx?.walletId == receiveWalletId
              ? walletTx?.toAddress
              : null);
    }
    return swap?.receiveAddress ??
        (tx == null || matchesReview ? reviewedRecipient : null) ??
        tx?.toAddress;
  }

  /// The external Liquid script yields a standard address, not the blinding
  /// public key in the confidential address entered in Send.
  bool isUnconfidentialRecipient(String? address) {
    if (address == null) return false;
    final tx = transaction?.walletTransaction;
    final output = tx?.destinationOutput;
    return tx?.isLiquid == true &&
        tx?.isOutgoing == true &&
        output?.isOwn == false &&
        output?.address == address;
  }

  /// Total amount the sender's wallet lost on the negotiated Payjoin, or
  /// null when no negotiated proposal was observed. Details itemizes it.
  int? get payjoinSenderDebitSat {
    final sender = _settledSender;
    return sender == null ? null : sender.amountSat + sender.feeSat;
  }

  int? get _observedSourceDebit => _sourceFundingTransaction?.amountSat;

  WalletTransaction? get _sourceFundingTransaction {
    final tx = transaction?.walletTransaction;
    if (tx == null || !tx.isOutgoing) return null;
    final swap = transaction?.swap;
    final record = transaction?.orderSwap;
    final (walletId, txId) = switch (swap) {
      ChainSwap(:final sendWalletId, :final sendTxid) ||
      LnSendSwap(
        :final sendWalletId,
        :final sendTxid,
      ) => (sendWalletId, sendTxid),
      _ => (record?.sourceWalletId, record?.canonicalWalletTransactionId),
    };
    return tx.walletId == walletId && tx.txId == txId ? tx : null;
  }

  bool get isRefund => transaction?.swap?.isRefundedToUs ?? false;

  int? get originalDestinationQuoteSat {
    final swap = transaction?.swap;
    if (swap is! ChainSwap || swap.recovered) return null;
    // A refund fee replaces the claim fee in aggregate fees. It must not
    // change the original destination quote reconstructed for the sheet.
    final original = swap.copyWith(fees: swap.fees?.copyWith(refundFee: null));
    return _positive(original.receieveAmount);
  }

  TransactionFeeSummary? feeSummary({int? pendingFeeSat}) {
    final swap = transaction?.swap;
    final lines = _fees;
    if (pendingFeeSat != null &&
        pendingFeeSat >= 0 &&
        transaction?.walletTransaction == null &&
        swap == null &&
        lines.isEmpty) {
      lines.add((fee: DetailsFee.transaction, sats: pendingFeeSat));
    }
    final hasUnfundedLockup =
        _sourceFundingTransaction == null &&
        swap?.sendTxId == null &&
        lines.any((line) => line.fee == DetailsFee.lockup);
    if ((detailsSourceDebitSat, feeSettlementCreditSat)
        case (final debit?, final credit?)
        when swap is ChainSwap &&
            !isRefund &&
            (_sourceFundingTransaction != null || swap.sendTxId != null)) {
      // The schedule can differ from the settled cost in either direction.
      final adjustment = debit - credit - _totalFeeSat(lines);
      if (adjustment != 0) {
        lines.add((fee: DetailsFee.adjustment, sats: adjustment));
      }
    }
    if (lines.isEmpty) return null;
    final hasQuotedLightningFees =
        !isRefund &&
        swap is LnSendSwap &&
        _observedLightningSwapFee == null &&
        lines.any((line) => line.fee != DetailsFee.lockup);
    final orderSwapStatus = transaction?.orderSwap?.localStatus;
    final hasQuotedOrderFees =
        orderSwapStatus != null &&
        orderSwapStatus != OrderSwapLocalStatus.completed &&
        lines.any((line) => line.fee == DetailsFee.swap);
    return TransactionFeeSummary(
      lines,
      isEstimate:
          hasUnfundedLockup || hasQuotedLightningFees || hasQuotedOrderFees,
      serviceFeePercent:
          swap != null &&
              !isRefund &&
              !swap.recovered &&
              lines.any(
                (line) =>
                    line.fee == DetailsFee.service ||
                    line.fee == DetailsFee.swap,
              )
          ? swap.fees?.boltzPercent
          : null,
    );
  }

  int? get lightningSendWalletDebitSat {
    final funding = _sourceFundingTransaction;
    if (_observedLightningSwapFee == null || funding == null) return null;
    return funding.amountSat + funding.feeSat;
  }

  int? get feeSettlementCreditSat => switch (transaction?.swap) {
    ChainSwap() || LnReceiveSwap() when !isRefund => _swapDestinationCredit,
    _ => null,
  };

  /// Keep paid and quoted components distinct. A refund does not pay the swap
  /// service or claim cost, and a rescued swap has no trustworthy fee quote.
  List<DetailsFeeAmount> get _fees {
    final tx = transaction;
    if (tx?.orderSwap case final record?) {
      return [
        if (_nonNegative(_sourceFundingTransaction?.feeSat) case final fee?)
          (fee: DetailsFee.transaction, sats: fee),
        if (_orderSwapFeeSat(record) case final fee?)
          (fee: DetailsFee.swap, sats: fee),
      ];
    }
    final walletTx = _payjoinWalletTransaction ?? tx?.walletTransaction;
    final swap = tx?.swap;
    final recorded = swap?.fees;
    if (swap != null) {
      final actualLockupFee = _sourceFundingTransaction?.feeSat;
      if (isRefund) {
        return [
          if (_positive(actualLockupFee ?? recorded?.lockupFee) case final fee?)
            (fee: DetailsFee.lockup, sats: fee),
          if (_positive(recorded?.refundFee ?? refundTransaction?.feeSat)
              case final fee?)
            (fee: DetailsFee.refund, sats: fee),
        ];
      }
      if (swap.recovered) {
        final serviceFee = recorded?.boltzFee;
        final debit = sourceDebitSat;
        final credit = _swapDestinationCredit;
        return [
          if (_positive(serviceFee) case final fee?)
            (fee: DetailsFee.service, sats: fee),
          if (debit != null && credit != null && serviceFee != null)
            if (_positive(debit - credit - serviceFee) case final fee?)
              (fee: DetailsFee.network, sats: fee),
        ];
      }
      final providerFees = [
        if (_positive(recorded?.claimFee) case final fee?)
          (fee: DetailsFee.claim, sats: fee),
        if (_positive(recorded?.serverNetworkFees) case final fee?)
          (fee: DetailsFee.server, sats: fee),
        if (_positive(
              recorded?.boltzPercent != null
                  ? recorded?.boltzFeeFromPercent(swap.amountSat)
                  : recorded?.boltzFee,
            )
            case final fee?)
          (fee: DetailsFee.service, sats: fee),
      ];
      final observed = _observedLightningSwapFee;
      return [
        if (_positive(actualLockupFee ?? recorded?.lockupFee) case final fee?)
          (fee: DetailsFee.lockup, sats: fee),
        // A schedule can round individual costs differently from the funded
        // lockup. Keep its breakdown only when it reconciles to the paid debit.
        if (observed == null || _totalFeeSat(providerFees) == observed)
          ...providerFees
        else if (observed > 0)
          (fee: DetailsFee.swap, sats: observed),
      ];
    }
    return [
      if (walletTx?.isOutgoing == true || walletTx?.isLiquid == true)
        if (_nonNegative(_settledSender?.feeSat ?? walletTx?.feeSat)
            case final fee?)
          (fee: DetailsFee.transaction, sats: fee),
      if (_positive(
            tx?.copyWith(walletTransaction: walletTx).payjoinFeeContributionSat,
          )
          case final fee?)
        (fee: DetailsFee.payjoinContribution, sats: fee),
    ];
  }

  int? _orderSwapFeeSat(OrderSwapRecord record) {
    if (record.localStatus
        case OrderSwapLocalStatus.expired ||
            OrderSwapLocalStatus.failed ||
            OrderSwapLocalStatus.refunded) {
      return null;
    }
    if (orderSwapLightningRecipientSat case final recipient?
        when record.localStatus == OrderSwapLocalStatus.completed) {
      if (_observedSourceDebit case final funded?) {
        return _positive(funded - recipient);
      }
    }
    final order = record.order;
    if (order == null) return null;
    return _positive((order.payinAmountSat - order.payoutAmountSat).toInt());
  }

  ({int amountSat, int feeSat})? get _settledSender {
    final tx = transaction;
    final payjoin = tx?.payjoin;
    final walletTx = _payjoinWalletTransaction;
    if (tx == null ||
        payjoin is! PayjoinSenderSession ||
        walletTx == null ||
        walletTx.txId != payjoin.txId) {
      return null;
    }
    final senderFee = tx
        .copyWith(walletTransaction: walletTx)
        .payjoinSenderFeeSat;
    return senderFee == null
        ? null
        : (amountSat: payjoin.amountSat, feeSat: senderFee);
  }

  int? get _swapDestinationCredit =>
      _settlementCredit?.amountSat ??
      resolvedClaimSat ??
      _linkedDestinationCredit;

  int? get lightningInvoiceSat => transaction?.swap is LnReceiveSwap
      ? _nonNegative(transaction?.swap?.sendAmount)
      : null;

  int? get lightningSendRecipientSat => switch (transaction?.swap) {
    final LnSendSwap swap => _positive(swap.amountSat),
    _ => null,
  };

  int? get orderSwapLightningRecipientSat => switch (transaction?.orderSwap) {
    final record?
        when record.sourceWalletId != null &&
            record.outNetwork == OrderSwapNetwork.lightning =>
      _orderSwapPayoutSat(record),
    _ => null,
  };

  int? _orderSwapPayoutSat(OrderSwapRecord record) =>
      (record.order?.payoutAmountSat ??
              (record.isInAmountFixed
                  ? record.quotedCounterpartAmountSat
                  : record.requestedAmountSat))
          ?.toInt();

  int? get _observedLightningSwapFee {
    if (transaction?.swap?.swapCompleted != true) return null;
    final recipient = lightningSendRecipientSat;
    final funded = _observedSourceDebit;
    return recipient == null || funded == null
        ? null
        : _nonNegative(funded - recipient);
  }

  int? get _linkedDestinationCredit {
    final tx = transaction?.walletTransaction;
    if (tx == null || !tx.isIncoming) return null;
    final target = settlementTargetOf(transaction);
    if (target != null) return target.matchingCredit(tx)?.amountSat;
    final id = switch (transaction?.swap) {
      ChainSwap(:final receiveWalletId) => receiveWalletId,
      LnReceiveSwap(:final receiveWalletId) => receiveWalletId,
      _ => transaction?.orderSwap?.destinationWalletId,
    };
    return id == tx.walletId ? tx.amountSat : null;
  }

  DetailsAmount? get amount {
    final tx = transaction;
    if (tx == null) return null;
    final walletTx = tx.walletTransaction;
    final swap = tx.swap;
    if (swap != null) {
      if (isRefund) {
        return _sats(
          refundTransaction?.amountSat,
          DetailsSign.credit,
          DetailsQualifier.refunded,
        );
      }
      final claim = _swapDestinationCredit;
      return switch (swap) {
        ChainSwap() when selectedLeg == TransactionPaymentLeg.source => _sats(
          sourceDebitSat,
          DetailsSign.debit,
          _observedSourceDebit == null ? DetailsQualifier.requested : null,
        ),
        ChainSwap() => _sats(
          claim ?? (swap.recovered ? null : _nonNegative(swap.receieveAmount)),
          DetailsSign.credit,
          claim != null
              ? DetailsQualifier.received
              : swap.nextAction == SwapAction.refund
              ? DetailsQualifier.refundPendingToReceive
              : DetailsQualifier.toReceive,
        ),
        LnReceiveSwap() => _sats(
          claim ?? _nonNegative(swap.receieveAmount),
          DetailsSign.credit,
          claim == null ? DetailsQualifier.toReceive : null,
        ),
        LnSendSwap() when swap.nextAction == SwapAction.refund => _sats(
          sourceDebitSat,
          DetailsSign.debit,
          DetailsQualifier.refundPendingSent,
        ),
        LnSendSwap() => _sats(
          lightningSendRecipientSat,
          DetailsSign.debit,
          swap.swapCompleted ? null : DetailsQualifier.requested,
        ),
      };
    }
    if (tx.orderSwap case final record?) {
      if (record.localStatus == OrderSwapLocalStatus.refunded) return null;
      if (selectedLeg == TransactionPaymentLeg.source) {
        if (record.outNetwork == OrderSwapNetwork.lightning) {
          return _sats(
            orderSwapLightningRecipientSat,
            DetailsSign.debit,
            record.localStatus == OrderSwapLocalStatus.completed
                ? null
                : DetailsQualifier.requested,
          );
        }
        return _sats(
          sourceDebitSat,
          DetailsSign.debit,
          _observedSourceDebit == null ? DetailsQualifier.requested : null,
        );
      }
      final credit = _settlementCredit?.amountSat ?? _linkedDestinationCredit;
      return _sats(
        credit ?? _orderSwapPayoutSat(record),
        DetailsSign.credit,
        credit != null ? DetailsQualifier.received : DetailsQualifier.toReceive,
      );
    }
    if (tx.order case final order?) {
      final (signedMagnitude, currency) = orderAmountInDisplayUnit(
        order,
        orderHeroLeg,
      );
      return (
        magnitude: signedMagnitude.abs(),
        currency: currency,
        sign: isExpiredUnfundedBuy
            ? DetailsSign.none
            : order.isIncoming && signedMagnitude >= 0
            ? DetailsSign.credit
            : DetailsSign.debit,
        qualifier: isExpiredUnfundedBuy
            ? DetailsQualifier.expired
            : !order.isCompleted()
            ? DetailsQualifier.requested
            : null,
      );
    }
    final settled = _payjoinWalletTransaction ?? walletTx ?? _settlementCredit;
    if (settled != null) {
      return _sats(
        _settledSender?.amountSat ?? settled.amountSat,
        settled.isIncoming ? DetailsSign.credit : DetailsSign.debit,
        null,
      );
    }
    final payjoin = tx.payjoin;
    return _sats(
      payjoin?.amountSat,
      payjoin is PayjoinSenderSession ? DetailsSign.debit : DetailsSign.credit,
      tx.displayPayjoinStatus == PayjoinStatus.expired
          ? DetailsQualifier.notReceived
          : DetailsQualifier.requested,
    );
  }
}

int? _positive(int? sat) => sat != null && sat > 0 ? sat : null;
int? _nonNegative(int? sat) => sat != null && sat >= 0 ? sat : null;
int _totalFeeSat(List<DetailsFeeAmount> lines) =>
    lines.fold(0, (sum, line) => sum + line.sats);

DetailsAmount? _sats(int? sat, DetailsSign sign, DetailsQualifier? qualifier) =>
    sat == null
    ? null
    : (
        magnitude: sat.abs(),
        currency: 'sats',
        sign: sign,
        qualifier: qualifier,
      );
