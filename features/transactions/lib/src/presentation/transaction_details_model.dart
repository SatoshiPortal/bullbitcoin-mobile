import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';

import '../domain/entities/transaction.dart';
import '../domain/entities/wallet_transaction.dart';
import '../domain/transaction_label_policy.dart';
import '../domain/transaction_settlement.dart';
import 'blocs/transaction_details/transaction_details_cubit.dart';

enum DetailsSign { credit, debit, none }

enum DetailsQualifier {
  expectedCredit,
  destinationCredit,
  destinationQuoteRefundPending,
  refundCredit,
  fundingSent,
  fundingRefundPending,
  requested,
  requestExpired,
  notFundedExpired,
}

enum DetailsTitle {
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
}

/// A magnitude and an explicit direction, not a signed number. In particular,
/// a quote can describe the direction of a leg without recording a settlement.
typedef DetailsAmount = ({
  num magnitude,
  String currency,
  DetailsSign sign,
  DetailsQualifier? qualifier,
});

enum DetailsOrderLeg { payin, payout }

enum DetailsFee {
  transaction,
  lockup,
  claim,
  refund,
  server,
  service,
  network,
  payjoinContribution,
}

typedef DetailsFeeAmount = ({DetailsFee fee, int sats});

final class TransactionDetailsModel {
  final TransactionDetailsState state;
  final WalletTransaction? settlement;

  const TransactionDetailsModel(this.state, {this.settlement});

  Transaction? get transaction => state.transaction;

  WalletTransaction? get _settlementCredit {
    final tx = settlement;
    final target = settlementTargetOf(transaction);
    return tx != null &&
            target != null &&
            tx.isIncoming &&
            tx.txId == target.txId &&
            tx.walletId == target.walletId
        ? tx
        : null;
  }

  WalletTransaction? get refundTransaction =>
      state.swapRefundTransaction ?? (isRefund ? _settlementCredit : null);

  /// Prefer the visible leg's actual confirmation over any protocol timestamp.
  DateTime? get date {
    final tx = transaction;
    final walletTx = refundTransaction ?? tx?.walletTransaction;
    return tx?.order?.createdAt ??
        walletTx?.confirmationTime ??
        tx?.swap?.creationTime ??
        tx?.orderSwap?.createdAt ??
        tx?.payjoin?.createdAt;
  }

  bool get canAddNote => switch (state.walletTransaction) {
    final tx? => TransactionLabelPolicy.canAdd(tx.labels.length),
    null => false,
  };

  bool get canSpeedUp {
    final tx = transaction;
    final walletTx = tx?.walletTransaction;
    return walletTx != null &&
        walletTx.isOutgoing &&
        !walletTx.isConfirmed &&
        walletTx.isRbf &&
        walletTx.isBitcoin &&
        state.wallet?.signer == WalletSigner.local &&
        tx?.isSwap != true;
  }

  bool get isExpiredUnfundedBuy => switch (transaction?.order) {
    final BuyOrder order =>
      order.isExpired() &&
          state.walletTransaction == null &&
          (order.payinStatus == OrderPayinStatus.awaitingPayment ||
              order.payinStatus == OrderPayinStatus.notStarted) &&
          order.payoutStatus == OrderPayoutStatus.notStarted,
    _ => false,
  };

  DetailsOrderLeg get orderHeroLeg => switch (transaction?.order) {
    SellOrder() || WithdrawOrder() => DetailsOrderLeg.payin,
    BuyOrder() when isExpiredUnfundedBuy => DetailsOrderLeg.payin,
    _ => DetailsOrderLeg.payout,
  };

  DetailsTitle? get title {
    final tx = transaction;
    if (tx == null) return null;
    final walletTx = tx.walletTransaction;
    final swap = tx.swap;
    if (swap != null) {
      if (swap.swapRefunded || swap.refundTxId != null) {
        return swap.isChainSwap
            ? DetailsTitle.transferRefunded
            : DetailsTitle.refund;
      }
      return switch (swap) {
        ChainSwap() => DetailsTitle.transfer,
        LnSendSwap() =>
          swap.swapCompleted
              ? DetailsTitle.sentViaLightning
              : DetailsTitle.lightningPayment,
        LnReceiveSwap() =>
          walletTx?.isConfirmed == true
              ? DetailsTitle.received
              : DetailsTitle.lightningReceive,
      };
    }
    if (tx.orderSwap != null) return DetailsTitle.transfer;
    if (tx.order case final order?) {
      return switch (order) {
        BuyOrder() when isExpiredUnfundedBuy => DetailsTitle.bitcoinBuyExpired,
        BuyOrder() =>
          order.isCompleted()
              ? DetailsTitle.boughtBitcoin
              : DetailsTitle.bitcoinPurchase,
        SellOrder() =>
          order.isCompleted()
              ? DetailsTitle.soldBitcoin
              : DetailsTitle.bitcoinSale,
        _ => DetailsTitle.exchangeOrder,
      };
    }
    final payjoin = tx.payjoin;
    if (payjoin != null) {
      return switch ((
        tx.displayPayjoinStatus,
        walletTx?.isConfirmed,
        payjoin,
      )) {
        (PayjoinStatus.expired, _, _) when walletTx == null =>
          DetailsTitle.payjoinExpired,
        (PayjoinStatus.completed, true, PayjoinReceiverSession()) =>
          DetailsTitle.payjoinReceived,
        (PayjoinStatus.completed, true, PayjoinSenderSession()) =>
          DetailsTitle.payjoinSent,
        (PayjoinStatus.aborted, _, PayjoinReceiverSession())
            when walletTx != null =>
          DetailsTitle.received,
        (PayjoinStatus.aborted, _, _) when walletTx != null => _chainTitle(tx),
        (_, _, PayjoinSenderSession() && final sender)
            when sender.spendFailure != null && walletTx == null =>
          DetailsTitle.payjoinPaused,
        _ => DetailsTitle.payjoinRequest,
      };
    }
    return _chainTitle(tx);
  }

  DetailsTitle _chainTitle(Transaction tx) {
    if (tx.walletTransaction?.isConfirmed == true) {
      return tx.isIncoming ? DetailsTitle.received : DetailsTitle.sent;
    }
    if (tx.isIncoming) return DetailsTitle.incomingPayment;
    return tx.isLiquid
        ? DetailsTitle.liquidPayment
        : DetailsTitle.bitcoinPayment;
  }

  /// Amount spent on the original lockup, not the debit/credit of whichever
  /// wallet opened this route. A rescued swap may not know the source amount.
  int? get sourceDebitSat {
    final swap = transaction?.swap;
    final tx = state.walletTransaction;
    if (swap case ChainSwap()) {
      if (tx != null && tx.txId == swap.sendTxId && tx.isOutgoing) {
        return tx.amountSat;
      }
      return _positive(swap.paymentAmount);
    }
    final record = transaction?.orderSwap;
    if (record == null) return null;
    return _positive(
      record.order?.payinAmountSat.toInt() ??
          (record.isInAmountFixed
                  ? record.requestedAmountSat
                  : record.quotedCounterpartAmountSat)
              ?.toInt(),
    );
  }

  bool get isRefund => switch (transaction?.swap) {
    final swap? => swap.swapRefunded || swap.refundTxId != null,
    _ => false,
  };

  int? get originalDestinationQuoteSat {
    final swap = transaction?.swap;
    if (swap is! ChainSwap || swap.recovered) return null;
    // A refund fee replaces the claim fee in aggregate fees. It must not
    // change the original destination quote reconstructed for the sheet.
    final original = swap.copyWith(fees: swap.fees?.copyWith(refundFee: null));
    return _positive(original.receieveAmount);
  }

  DetailsFeeAmount? get separateLockupFee {
    final swap = transaction?.swap;
    if (isRefund || (swap is! ChainSwap && swap is! LnSendSwap)) return null;
    return fees.where((fee) => fee.fee == DetailsFee.lockup).firstOrNull;
  }

  /// Keep paid and quoted components distinct. A refund does not pay the swap
  /// service or claim cost, and a rescued swap has no trustworthy fee quote.
  List<DetailsFeeAmount> get fees {
    final tx = transaction;
    final walletTx = tx?.walletTransaction;
    final swap = tx?.swap;
    final recorded = swap?.fees;
    if (swap != null) {
      final actualLockupFee =
          walletTx?.isOutgoing == true && walletTx?.txId == swap.sendTxId
          ? walletTx?.feeSat
          : null;
      if (isRefund) {
        return [
          if (_positive(recorded?.lockupFee ?? actualLockupFee) case final fee?)
            (fee: DetailsFee.lockup, sats: fee),
          if (_positive(recorded?.refundFee ?? refundTransaction?.feeSat)
              case final fee?)
            (fee: DetailsFee.refund, sats: fee),
        ];
      }
      if (swap.recovered) {
        final serviceFee = recorded?.boltzFee;
        final debit = sourceDebitSat;
        final credit = state.swapClaimedAmountSat;
        return [
          if (_positive(serviceFee) case final fee?)
            (fee: DetailsFee.service, sats: fee),
          if (debit != null && credit != null && serviceFee != null)
            if (_positive(debit - credit - serviceFee) case final fee?)
              (fee: DetailsFee.network, sats: fee),
        ];
      }
      return [
        if (_positive(recorded?.lockupFee ?? actualLockupFee) case final fee?)
          (fee: DetailsFee.lockup, sats: fee),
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
    }
    return [
      if (walletTx?.isOutgoing == true || walletTx?.isLiquid == true)
        if (_positive(tx?.payjoinSenderFeeSat ?? walletTx?.feeSat)
            case final fee?)
          (fee: DetailsFee.transaction, sats: fee),
      if (_positive(tx?.payjoinFeeContributionSat) case final fee?)
        (fee: DetailsFee.payjoinContribution, sats: fee),
    ];
  }

  DetailsAmount? get hero {
    final tx = transaction;
    if (tx == null) return null;
    final walletTx = tx.walletTransaction;
    final swap = tx.swap;
    if (swap != null) {
      if (isRefund) {
        return _sats(
          refundTransaction?.amountSat,
          DetailsSign.credit,
          DetailsQualifier.refundCredit,
        );
      }
      final claim = _settlementCredit?.amountSat ?? state.swapClaimedAmountSat;
      return switch (swap) {
        ChainSwap() => _sats(
          _positive(
            claim ??
                (walletTx?.isIncoming == true ? walletTx?.amountSat : null) ??
                (swap.recovered ? null : swap.receieveAmount),
          ),
          DetailsSign.credit,
          swap.nextAction == SwapAction.refund
              ? DetailsQualifier.destinationQuoteRefundPending
              : claim != null || walletTx?.isIncoming == true
              ? DetailsQualifier.destinationCredit
              : DetailsQualifier.expectedCredit,
        ),
        LnReceiveSwap() => _sats(
          walletTx?.amountSat ?? _positive(swap.receieveAmount),
          DetailsSign.credit,
          walletTx == null ? DetailsQualifier.expectedCredit : null,
        ),
        LnSendSwap() => _sats(
          (walletTx?.isOutgoing == true ? walletTx?.amountSat : null) ??
              _positive(swap.paymentAmount),
          DetailsSign.debit,
          swap.nextAction == SwapAction.refund
              ? DetailsQualifier.fundingRefundPending
              : swap.swapCompleted
              ? null
              : swap.sendTxId != null
              ? DetailsQualifier.fundingSent
              : DetailsQualifier.requested,
        ),
      };
    }
    if (tx.orderSwap case final record?) {
      if (record.localStatus == OrderSwapLocalStatus.refunded) return null;
      final credit =
          _settlementCredit?.amountSat ??
          (walletTx?.isIncoming == true ? walletTx?.amountSat : null);
      return _sats(
        credit ??
            record.order?.payoutAmountSat.toInt() ??
            (record.isInAmountFixed
                    ? record.quotedCounterpartAmountSat
                    : record.requestedAmountSat)
                ?.toInt(),
        DetailsSign.credit,
        credit != null
            ? DetailsQualifier.destinationCredit
            : DetailsQualifier.expectedCredit,
      );
    }
    if (tx.order case final order?) {
      final (amount, currency) = orderHeroLeg == DetailsOrderLeg.payin
          ? (order.payinAmount, order.payinCurrency)
          : (order.payoutAmount, order.payoutCurrency);
      final signedMagnitude = currency == 'BTC' || currency == 'LBTC'
          ? ConvertAmount.btcToSats(amount)
          : amount;
      return (
        magnitude: signedMagnitude.abs(),
        currency: currency == 'BTC' || currency == 'LBTC' ? 'sats' : currency,
        sign: isExpiredUnfundedBuy
            ? DetailsSign.none
            : order.isIncoming && signedMagnitude >= 0
            ? DetailsSign.credit
            : DetailsSign.debit,
        qualifier: isExpiredUnfundedBuy
            ? DetailsQualifier.notFundedExpired
            : !order.isCompleted()
            ? DetailsQualifier.requested
            : null,
      );
    }
    if (walletTx != null) {
      return _sats(
        walletTx.amountSat,
        walletTx.isIncoming ? DetailsSign.credit : DetailsSign.debit,
        null,
      );
    }
    final payjoin = tx.payjoin;
    return _sats(
      payjoin?.amountSat,
      payjoin is PayjoinSenderSession ? DetailsSign.debit : DetailsSign.credit,
      tx.displayPayjoinStatus == PayjoinStatus.expired
          ? DetailsQualifier.requestExpired
          : DetailsQualifier.requested,
    );
  }
}

int? _positive(int? sat) => sat != null && sat > 0 ? sat : null;

DetailsAmount? _sats(int? sat, DetailsSign sign, DetailsQualifier? qualifier) =>
    sat == null
    ? null
    : (
        magnitude: sat.abs(),
        currency: 'sats',
        sign: sign,
        qualifier: qualifier,
      );
