import 'package:bull_ui/pages.dart';
import 'package:swaps/swaps.dart';
import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:label_editor/label_editor.dart';
import 'package:swaps/order_swaps.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/presentation/order_l10n.dart';

import '../transactions_navigation.dart';

import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart' show bullTimeAgo;
import 'package:bull_ui/bull_ui.dart' show bullDateAndTime, bullDateLocale;
import 'package:intl/intl.dart' show DateFormat;

/// Feature-side entry point of the shared row.
class TransactionHistoryEntry extends StatelessWidget {
  const TransactionHistoryEntry(
    this._tx, {
    super.key,
    required this.onDetailsClosed,
    this.walletScoped = false,
    this.flat = false,
  });

  final Transaction _tx;

  /// The row is in one wallet's list: a swap shows that wallet's own side,
  /// its direction and exactly what it sent or received.
  final bool walletScoped;
  final bool flat;

  /// Called when the details screen this row opened is closed, so the list
  /// can pick up anything edited there, labels in particular.
  final VoidCallback onDetailsClosed;

  @override
  Widget build(BuildContext context) {
    final row = data(
      context,
      _tx,
      onDetailsClosed: onDetailsClosed,
      walletScoped: walletScoped,
    );
    if (!flat) return TransactionHistoryRow(row);
    final timestamp = _timestamp(_tx)?.toLocal();
    final now = DateTime.now();
    final date = timestamp == null
        ? null
        : DateTime(timestamp.year, timestamp.month, timestamp.day);
    final recent =
        date == DateTime(now.year, now.month, now.day) ||
        date == DateTime(now.year, now.month, now.day - 1);
    final subtitle =
        timestamp == null || row.status.stateLabel == null || _tx.isOngoingSwap
        ? null
        : recent
        ? DateFormat.jm(bullDateLocale(context)).format(timestamp)
        : bullDateAndTime(context, timestamp);
    return TransactionHistoryRow(
      row,
      flatTitle: switch (row.direction) {
        TransactionHistoryDirection.incoming => context.loc.txDetailsReceived,
        TransactionHistoryDirection.outgoing => context.loc.txDetailsSent,
        TransactionHistoryDirection.transfer =>
          context.loc.transactionFilterTransfer,
        TransactionHistoryDirection.exchange => row.networkLabel,
      },
      flatSubtitle: subtitle,
    );
  }

  static TransactionHistoryRowData data(
    BuildContext context,
    Transaction transaction, {
    required VoidCallback onDetailsClosed,
    Key? rowKey,
    bool walletScoped = false,
  }) {
    final isLnSwap = transaction.isLnSwap;
    final isChainSwap = transaction.isChainSwap;
    final walletLeg =
        walletScoped &&
        transaction.isSwap &&
        transaction.walletTransaction != null;
    final order = transaction.isOrder ? transaction.order : null;
    final orderAmountAndCurrency = order?.amountAndCurrencyToDisplay();
    final labels = transaction.walletTransaction?.labels ?? const [];

    return TransactionHistoryRowData(
      key:
          rowKey ??
          ValueKey((
            transaction.walletTransaction?.walletId,
            transaction.walletTransaction?.txId,
            transaction.swap?.id,
            transaction.orderSwap?.localId,
            transaction.payjoin?.id,
            transaction.order?.orderId,
          )),
      direction: order != null
          ? TransactionHistoryDirection.exchange
          : !walletLeg && isChainSwap
          ? TransactionHistoryDirection.transfer
          : transaction.isOutgoing
          ? TransactionHistoryDirection.outgoing
          : TransactionHistoryDirection.incoming,
      isOngoing: transaction.isOngoingSwap,
      amountLabel:
          order?.displaysFiatAmount == true && orderAmountAndCurrency != null
          ? '${orderAmountAndCurrency.$1.toDouble().toStringAsFixed(2)} ${orderAmountAndCurrency.$2}'
          : null,
      signedSats:
          order?.displaysFiatAmount == true && orderAmountAndCurrency != null
          ? null
          : orderAmountAndCurrency != null
          ? orderAmountAndCurrency.$1.toInt()
          : walletLeg
          ? transaction.walletListAmountSat
          : transaction.swapListAmountSat,
      labels: labels.isEmpty
          ? const []
          : [LabelsWidget(labels: labels, maxCharacters: 12)],
      networkLabel: order != null
          ? order.typeLabel(context)
          : isLnSwap
          ? context.loc.transactionNetworkLightning
          : isChainSwap
          ? transaction.isLiquidToBitcoinSwap
                ? context.loc.transactionSwapLiquidToBitcoin
                : context.loc.transactionSwapBitcoinToLiquid
          : transaction.isBitcoin
          ? context.loc.transactionNetworkBitcoin
          : context.loc.transactionNetworkLiquid,
      networkColor: order != null
          ? context.bull.border
          : transaction.isOngoingSwap
          ? context.bull.border.withValues(alpha: 0.3)
          : transaction.isBitcoin
          ? context.bull.onTertiary
          : context.bull.tertiary,
      status: _status(context, transaction),
      onTap: () => _openTransaction(context, transaction, onDetailsClosed),
    );
  }

  static Future<void> _openTransaction(
    BuildContext context,
    Transaction tx,
    VoidCallback onDetailsClosed,
  ) async {
    final target = TransactionDetailsTarget.of(tx);
    if (target == null) return;

    // A row opened from the history is looked up, not followed: the details
    // first, the payment status one tap away when it has a scene.
    await TransactionsNavigation.openDetails(
      context,
      target,
      view: TransactionDetailsTab.details,
      fromHistory: true,
    );
    onDetailsClosed();
  }

  static TransactionHistoryStatusData _status(
    BuildContext context,
    Transaction tx,
  ) {
    final order = tx.isOrder ? tx.order : null;
    final timestamp = _timestamp(tx);
    final date = timestamp == null ? null : bullTimeAgo(context, timestamp);

    if (order != null && order.isCompleted() && date != null) {
      return TransactionHistoryStatusData(
        date,
        icon: Icons.check_circle,
        stateLabel: order.orderStatus.toTranslated(context),
      );
    } else if (order != null) {
      return TransactionHistoryStatusData(
        order.orderStatus.toTranslated(context),
      );
    } else if (tx.isSwap &&
        (tx.swap?.completionTime != null ||
            tx.swap?.status == SwapStatus.completed ||
            tx.orderSwap?.localStatus == OrderSwapLocalStatus.completed ||
            tx.orderSwap?.localStatus == OrderSwapLocalStatus.refunded)) {
      final refunded =
          tx.swap?.status == SwapStatus.refunded ||
          tx.orderSwap?.localStatus == OrderSwapLocalStatus.refunded;
      return TransactionHistoryStatusData(
        date ?? '',
        icon: Icons.check_circle,
        stateLabel: refunded
            ? context.loc.coreSwapsStatusRefunded
            : context.loc.coreSwapsStatusCompleted,
      );
    } else if (!tx.isSwap && (tx.walletTransaction?.isConfirmed ?? false)) {
      return TransactionHistoryStatusData(
        date ?? '',
        icon: Icons.check_circle,
        stateLabel: context.loc.coreWalletTransactionStatusConfirmed,
      );
    } else if (date != null && tx.isOngoingSwap) {
      return TransactionHistoryStatusData(
        date,
        icon: Icons.sync,
        mutedIcon: true,
        stateLabel: context.loc.transactionStatusInProgress,
      );
    }

    return TransactionHistoryStatusData(
      tx.isOngoingSwap
          ? context.loc.transactionStatusInProgress
          : context.loc.transactionStatusPending,
      icon: tx.isOngoingSwap ? Icons.sync : null,
      mutedIcon: true,
    );
  }

  static DateTime? _timestamp(Transaction tx) {
    if (tx.isSwap) {
      return tx.isOngoingSwap
          ? null
          : tx.swap?.completionTime ?? tx.orderSwap?.order?.completedAt;
    }
    final order = tx.isOrder ? tx.order : null;
    if (order != null) return order.completedAt;
    return tx.isBitcoin || tx.isLiquid ? tx.timestamp : null;
  }
}
