import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:exchange/exchange.dart';
import 'package:secrets/secrets.dart';
import 'package:swaps/swaps.dart';

import '../domain/entities/transaction.dart';
import '../domain/entities/wallet_transaction.dart';
import '../domain/transaction_label_policy.dart';
import '../domain/transaction_payment_projection.dart';
import 'blocs/transaction_details/transaction_details_cubit.dart';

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

final class TransactionDetailsModel {
  final TransactionDetailsState state;
  final WalletTransaction? settlement;
  final ({String? address, String walletId, String? txId})? reviewedRecipient;

  const TransactionDetailsModel(
    this.state, {
    this.settlement,
    this.reviewedRecipient,
  });

  Transaction? get transaction => state.transaction;

  TransactionPaymentProjection get payment => TransactionPaymentProjection(
    transaction,
    settlement: settlement,
    resolvedClaimSat: state.swapClaimedAmountSat,
    resolvedRefund: state.swapRefundTransaction,
  );

  WalletTransaction? get refundTransaction => payment.refundTransaction;
  bool get isRefund => payment.isRefund;
  bool get isExpiredUnfundedBuy => payment.isExpiredUnfundedBuy;
  DetailsOrderLeg get orderHeroLeg => payment.orderHeroLeg;
  DetailsAmount? get hero => payment.amount;
  String? get recipientAddress => payment.recipientAddress(
    reviewedRecipient: reviewedRecipient?.address,
    reviewedWalletId: reviewedRecipient?.walletId,
    reviewedTxId: reviewedRecipient?.txId,
  );

  /// An order is dated by its creation. Wallet and swap entries prefer the
  /// visible leg's confirmation when available.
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

  bool get canSpeedUp => payment.canAccelerateWallet(
    isLocallySigned: state.wallet?.signer == WalletSigner.local,
  );

  DetailsTitle? get title {
    final tx = transaction;
    if (tx == null) return null;
    final walletTx = tx.walletTransaction;
    final swap = tx.swap;
    if (swap != null) {
      if (isRefund) {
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
}
