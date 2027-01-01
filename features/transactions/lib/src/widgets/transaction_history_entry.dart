import 'package:transactions_pages/transactions_pages.dart';
import 'package:bitcoin_price/bitcoin_price.dart' show FiatAmountText;
import 'package:exchange/exchange.dart' show Order, OrderStatus, OrderType;
import 'package:swaps/swaps.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountScope, BullThemeX, BullTypographyX;
import 'package:label_editor/label_editor.dart';
import 'package:labels/labels.dart' show Label, LabelSystem;
import 'package:swaps/order_swaps.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/entities/wallet_transaction.dart';
import 'package:transactions/src/presentation/order_l10n.dart';

import '../transactions_navigation.dart';

import 'package:material_ui/material_ui.dart';

/// Feature-side entry point of the shared row.
class TransactionHistoryEntry extends StatelessWidget {
  const TransactionHistoryEntry(
    this._tx, {
    super.key,
    required this.onDetailsClosed,
    this.walletScoped = false,
    this.showDivider = true,
  });

  final Transaction _tx;

  /// The row is in one wallet's list: a swap shows that wallet's own side,
  /// its direction and exactly what it sent or received.
  final bool walletScoped;
  final bool showDivider;

  /// Called when the details screen this row opened is closed, so the list
  /// can pick up anything edited there, labels in particular.
  final VoidCallback onDetailsClosed;

  @override
  Widget build(BuildContext context) {
    final order = _tx.order;
    final dataOrder = _tx.isOrder ? order : null;
    final direction = dataOrder != null
        ? TransactionHistoryDirection.exchange
        : !_walletLeg && _tx.isChainSwap
        ? TransactionHistoryDirection.transfer
        : _tx.isOutgoing
        ? TransactionHistoryDirection.outgoing
        : TransactionHistoryDirection.incoming;
    final status = _status(context, _tx);
    final orderAmount = dataOrder?.amountAndCurrencyToDisplay();
    final fiat = dataOrder?.displaysFiatAmount == true ? orderAmount : null;
    final labels = _tx.walletTransaction?.labels ?? const [];
    final headingKind = switch (direction) {
      .incoming => TransactionHistoryTitleKind.received,
      .outgoing => TransactionHistoryTitleKind.sent,
      .transfer => TransactionHistoryTitleKind.transfer,
      .exchange => null,
    };
    final TransactionHistoryTitle title;
    if (walletScoped) {
      title = headingKind == null
          ? TransactionHistoryTitle.text(dataOrder?.typeLabel(context) ?? '')
          : TransactionHistoryTitle.kind(headingKind);
    } else {
      title = switch (order?.isCompleted() == true ? order?.orderType : null) {
        OrderType.buy => const TransactionHistoryTitle.kind(
          TransactionHistoryTitleKind.boughtBitcoin,
        ),
        OrderType.sell => const TransactionHistoryTitle.kind(
          TransactionHistoryTitleKind.soldBitcoin,
        ),
        _ =>
          order != null
              ? TransactionHistoryTitle.text(order.typeLabel(context))
              : _tx.isLnSwap
              ? const TransactionHistoryTitle.kind(
                  TransactionHistoryTitleKind.lightningPayment,
                )
              : headingKind == null
              ? TransactionHistoryTitle.text(
                  dataOrder?.typeLabel(context) ?? '',
                )
              : TransactionHistoryTitle.kind(headingKind),
      };
    }
    final sats = fiat != null
        ? null
        : orderAmount != null
        ? orderAmount.$1.toInt()
        : _isExitFee(labels)
        ? _exitFeeSats(_tx.walletTransaction)
        : _walletLeg
        ? _tx.walletListAmountSat
        : _tx.swapListAmountSat;
    final timestamp = walletScoped
        ? (status.settled && !_tx.isOngoingSwap
              ? _timestamp(_tx)?.toLocal()
              : null)
        : _tx.timestamp?.toLocal();
    return TransactionHistoryEntryRow(
      rowKey: ValueKey((
        _tx.walletTransaction?.walletId,
        _tx.walletTransaction?.txId,
        _tx.swap?.id,
        _tx.orderSwap?.localId,
        _tx.payjoin?.id,
        _tx.order?.orderId,
      )),
      direction: direction,
      title: title,
      network: order != null
          ? TransactionHistoryNetwork.exchange
          : _tx.isLnSwap
          ? TransactionHistoryNetwork.lightning
          : _tx.isChainSwap
          ? _tx.isLiquidToBitcoinSwap
                ? TransactionHistoryNetwork.liquidToBitcoin
                : TransactionHistoryNetwork.bitcoinToLiquid
          : _tx.isBitcoin
          ? TransactionHistoryNetwork.bitcoin
          : TransactionHistoryNetwork.liquid,
      amountLabel: fiat != null
          ? '${fiat.$1.abs().toStringAsFixed(2)} ${fiat.$2}'
          : null,
      signedSats: sats,
      fiat: sats == null ? null : activityFiatQuote(sats.abs()),
      labels: activityLabels(context, labels),
      status: status.status,
      time: timestamp,
      walletScoped: walletScoped,
      amountDirection: walletScoped || order == null
          ? null
          : _orderAmountDirection(order),
      highlightPendingIncoming: walletScoped,
      showFailedAmountSign:
          walletScoped && _tx.isSwap && _tx.walletTransaction != null,
      showDivider: showDivider,
      onTap: () => _openTransaction(context, _tx, onDetailsClosed),
    );
  }

  bool get _walletLeg =>
      walletScoped && _tx.isSwap && _tx.walletTransaction != null;

  static TransactionHistoryDirection _orderAmountDirection(Order order) {
    // Sell displays the Bitcoin pay-in; other types display their payout.
    final displayedSideSettled = order.orderType == OrderType.sell
        ? order.isPayinCompleted
        : order.isPayoutCompleted;
    if ((order.isCancelled() || order.isExpired()) && !displayedSideSettled) {
      return .exchange;
    }
    return switch (order.orderType) {
      OrderType.buy ||
      OrderType.sellUsdt ||
      OrderType.funding ||
      OrderType.balanceAdjustment ||
      OrderType.reward ||
      OrderType.refund => .incoming,
      OrderType.sell ||
      OrderType.withdraw ||
      OrderType.fiatPayment => .outgoing,
      _ => .exchange,
    };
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

  static ({TransactionHistoryEntryStatus status, bool settled}) _status(
    BuildContext context,
    Transaction tx,
  ) {
    final order = tx.isOrder ? tx.order : null;
    final date = _timestamp(tx);
    ({TransactionHistoryEntryStatus status, bool settled}) settled(
      TransactionHistoryState state,
    ) => (
      status: TransactionHistoryEntryStatus.settled(state, date),
      settled: true,
    );
    ({TransactionHistoryEntryStatus status, bool settled}) plain(
      TransactionHistoryState state,
    ) => (status: TransactionHistoryEntryStatus.state(state), settled: false);

    if (order != null && order.isCompleted() && date != null) {
      return settled(.completed);
    } else if (order != null) {
      return (
        status: TransactionHistoryEntryStatus.order(
          order.orderStatus.toTranslated(context),
          failed:
              order.orderStatus == OrderStatus.failed ||
              order.orderStatus == OrderStatus.rejected,
        ),
        settled: false,
      );
    } else if (tx.swap?.shownStatus == SwapStatus.refundable) {
      return plain(.inProgress);
    } else if (tx.swap?.shownStatus == SwapStatus.failed ||
        tx.orderSwap?.localStatus == OrderSwapLocalStatus.failed) {
      return plain(.failed);
    } else if (tx.isSwap &&
        (tx.swap?.completionTime != null ||
            tx.swap?.status == SwapStatus.completed ||
            tx.orderSwap?.localStatus == OrderSwapLocalStatus.completed ||
            tx.orderSwap?.localStatus == OrderSwapLocalStatus.refunded)) {
      final refunded =
          tx.swap?.status == SwapStatus.refunded ||
          tx.orderSwap?.localStatus == OrderSwapLocalStatus.refunded;
      return settled(refunded ? .refunded : .completed);
    } else if (!tx.isSwap && (tx.walletTransaction?.isConfirmed ?? false)) {
      return settled(.confirmed);
    } else if (date != null && tx.isOngoingSwap) {
      return settled(.inProgress);
    }
    return plain(tx.isOngoingSwap ? .inProgress : .pending);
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

/// The fiat line under a Bitcoin amount in Activity.
TransactionHistoryFiatBuilder activityFiatQuote(int sats) =>
    (context, style) => FiatAmountText.quote(
      sats,
      hideAmounts:
          BullAmountScope.maybeOf(context)?.snapshot.hideAmounts ?? true,
      style: style,
      color: style.color,
      amountOnly: true,
    );

/// An exit fee transaction pays nothing but its own fee.
bool _isExitFee(List<Label> labels) =>
    labels.any((label) => label.label == LabelSystem.arkExitFee.label);

/// What an exit fee changed in the wallet. The exit's own fee output pays part of the fee, all of it, or more: then the wallet receives the rest.
int? _exitFeeSats(WalletTransaction? tx) => tx == null
    ? null
    : tx.isOutgoing
    ? tx.amountSat + tx.feeSat
    : tx.amountSat;

/// The labels of a transaction, as an Activity row shows them.
List<Widget> activityLabels(BuildContext context, List<Label> labels) => [
  if (labels.isNotEmpty)
    LabelsWidget(
      labels: labels,
      plain: true,
      textStyle: context.bullType.caption.copyWith(
        color: context.bull.textMuted,
      ),
    ),
];
