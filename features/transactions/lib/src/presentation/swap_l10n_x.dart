import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:swaps/swaps.dart';
import 'package:flutter/widgets.dart';
import 'package:transactions_pages/transactions_pages.dart';

extension SwapStatusL10nX on SwapStatus {
  String displayName(BuildContext context) {
    switch (this) {
      case SwapStatus.pending:
        return context.loc.coreSwapsStatusPending;
      case SwapStatus.paid:
      case SwapStatus.claimable:
      case SwapStatus.canCoop:
        return context.loc.coreSwapsStatusInProgress;
      case SwapStatus.refundable:
        return context.loc.paymentStatusRefundInProgress;
      case SwapStatus.completed:
        return context.loc.coreSwapsStatusCompleted;
      case SwapStatus.refunded:
        return context.loc.coreSwapsStatusRefunded;
      case SwapStatus.expired:
        return context.loc.coreSwapsStatusExpired;
      case SwapStatus.failed:
        return context.loc.coreSwapsStatusFailed;
    }
  }
}

extension SwapStatusMessage on Swap {
  TransactionDetailsNoticeText? detailsNotice(BuildContext context) {
    if (this case ChainSwap(:final sendTxid, :final refundTxid)) {
      final loc = context.loc;
      return switch (status) {
        SwapStatus.pending => const TransactionDetailsNoticeText.kind(
          .swapChainPending,
        ),
        SwapStatus.paid => const TransactionDetailsNoticeText.kind(
          .swapChainPaid,
        ),
        SwapStatus.claimable => TransactionDetailsNoticeText.text(
          loc.coreSwapsChainClaimable,
        ),
        SwapStatus.refundable => TransactionDetailsNoticeText.text(
          loc.coreSwapsChainRefundable,
        ),
        SwapStatus.canCoop => TransactionDetailsNoticeText.text(
          loc.coreSwapsChainCanCoop,
        ),
        SwapStatus.completed when refundTxid == null =>
          TransactionDetailsNoticeText.text(loc.coreSwapsChainCompletedSuccess),
        SwapStatus.refunded when !isRefundedToUs =>
          TransactionDetailsNoticeText.text(loc.coreSwapsChainFailedRefunding),
        SwapStatus.completed ||
        SwapStatus.refunded => TransactionDetailsNoticeText.text(
          loc.coreSwapsChainCompletedRefunded,
        ),
        SwapStatus.expired => TransactionDetailsNoticeText.text(
          loc.coreSwapsChainExpired,
        ),
        SwapStatus.failed when sendTxid != null =>
          TransactionDetailsNoticeText.text(loc.coreSwapsChainFailedRefunding),
        SwapStatus.failed => const TransactionDetailsNoticeText.kind(
          .swapChainFailed,
        ),
      };
    }
    final message = _lightningMessage(context);
    return message.trim().isEmpty
        ? null
        : TransactionDetailsNoticeText.text(message);
  }

  String _lightningMessage(BuildContext context) {
    if (isLnReceiveSwap) {
      switch (status) {
        case SwapStatus.pending:
          return context.loc.coreSwapsLnReceivePending;
        case SwapStatus.paid:
          return context.loc.coreSwapsLnReceivePaid;
        case SwapStatus.claimable:
          return context.loc.coreSwapsLnReceiveClaimable;
        case SwapStatus.refundable:
          return context.loc.coreSwapsLnReceiveRefundable;
        case SwapStatus.canCoop:
          return context.loc.coreSwapsLnReceiveCanCoop;
        case SwapStatus.completed:
          return context.loc.coreSwapsLnReceiveCompleted;
        case SwapStatus.refunded:
          return context.loc.coreSwapsLnReceiveFailed;
        case SwapStatus.expired:
          return context.loc.coreSwapsLnReceiveExpired;
        case SwapStatus.failed:
          return context.loc.coreSwapsLnReceiveFailed;
      }
    } else if (isLnSendSwap) {
      switch (status) {
        case SwapStatus.pending:
          return context.loc.coreSwapsLnSendPending;
        case SwapStatus.paid:
          return context.loc.coreSwapsLnSendPaid;
        case SwapStatus.claimable:
          return context.loc.coreSwapsLnSendClaimable;
        case SwapStatus.refundable:
          return context.loc.coreSwapsLnSendRefundable;
        case SwapStatus.canCoop:
          return context.loc.coreSwapsLnSendCanCoop;
        case SwapStatus.completed:
          final swap = this;
          if (swap is LnSendSwap && swap.refundTxid != null) {
            return context.loc.coreSwapsLnSendCompletedRefunded;
          } else {
            return context.loc.coreSwapsLnSendCompletedSuccess;
          }
        case SwapStatus.refunded:
          return isRefundedToUs
              ? context.loc.coreSwapsLnSendCompletedRefunded
              : context.loc.coreSwapsLnSendFailedRefunding;
        case SwapStatus.expired:
          return context.loc.coreSwapsLnSendExpired;
        case SwapStatus.failed:
          final swap = this;
          if (swap is LnSendSwap && swap.sendTxid != null) {
            return context.loc.coreSwapsLnSendFailedRefunding;
          } else {
            return context.loc.coreSwapsLnSendFailed;
          }
      }
    }
    return "";
  }
}
