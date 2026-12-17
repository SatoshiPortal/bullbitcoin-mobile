import 'package:bull_ui/bull_ui.dart' show BullBottomSheet;
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transactions/src/presentation/blocs/transactions_cubit.dart';
import 'package:transactions/src/presentation/transaction_failure_l10n.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:transactions/src/widgets/exchange_orders_notice.dart';
import 'package:transactions/src/widgets/ongoing_swaps.dart';
import 'package:transactions/src/widgets/transaction_history_entry.dart';

class TransactionsView extends StatelessWidget {
  final Future<void> Function(BuildContext) refreshWallets;
  final void Function(BuildContext) openReceive;
  final void Function(BuildContext) openBuy;

  const TransactionsView({
    super.key,
    required this.refreshWallets,
    required this.openReceive,
    required this.openBuy,
  });

  Future<void> _showFilters(
    BuildContext context,
    TransactionsCubit cubit,
  ) async {
    final loc = context.loc;
    final state = cubit.state;
    String label(TransactionsFilter filter) => switch (filter) {
      .all => loc.transactionFilterAll,
      .send => loc.transactionFilterSend,
      .receive => loc.transactionFilterReceive,
      .swap => loc.transactionFilterTransfer,
      .payjoin => loc.transactionFilterPayjoin,
      .sell => loc.transactionFilterSell,
      .buy => loc.transactionFilterBuy,
      .withdraw => loc.transactionFilterWithdraw,
      .pay => loc.transactionFilterPay,
      .funding => loc.transactionFilterFunding,
      .reward => loc.transactionFilterReward,
      .refund => loc.transactionFilterRefund,
    };
    final result = await BullBottomSheet.show<TransactionsFilter>(
      context: context,
      child: TransactionHistoryFilterSheet(
        selection: state.filter,
        all: TransactionsFilter.all,
        walletTypes: {
          if (!state.exchangeOnly)
            for (final filter in TransactionsFilter.walletTypes)
              filter: label(filter),
        },
        orderTypes: {
          if (state.exchangeOnly)
            TransactionsFilter.all: loc.transactionFilterAll,
          for (final filter in TransactionsFilter.orderTypes)
            filter: label(filter),
        },
        copy: (
          title: loc.activityFilters,
          walletActivity: loc.activityWallet,
          exchangeOrders: loc.activityOrders,
          reset: loc.activityReset,
          apply: loc.activityApply,
        ),
      ),
    );
    if (result != null && context.mounted) cubit.setFilter(result);
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<TransactionsCubit>();
    final state = cubit.state;
    final loc = context.loc;
    final failure = state.failure?.toTranslated(context);
    final txsByDay = state.filteredTransactionsByDay;
    final ongoingSwaps = state.ongoingSwaps;
    // Transfers do not belong under unrelated filters such as Send or Buy.
    final showOngoingSwaps =
        state.filter == TransactionsFilter.all ||
        state.filter == TransactionsFilter.swap;

    return TransactionHistoryPage(
      title: loc.activityTitle,
      filterLabel: loc.activityFilters,
      loadingMessage: loc.transactionListLoadingTransactions,
      pendingLabel: loc.transactionListPending,
      todayLabel: loc.transactionListToday,
      yesterdayLabel: loc.transactionListYesterday,
      emptyMessage: state.filter == TransactionsFilter.all
          ? loc.transactionListNoTransactions
          : loc.activityNoMatches,
      empty: (
        title: loc.activityEmptyTitle,
        description: loc.activityEmptyBody,
        receiveLabel: loc.activityReceive,
        buyLabel: loc.buyTitle,
        onReceive: () => openReceive(context),
        onBuy: () => openBuy(context),
      ),
      errorMessage: failure,
      hasActivity:
          failure == null &&
          ((txsByDay?.isNotEmpty ?? false) ||
              (ongoingSwaps?.isNotEmpty ?? false) ||
              (state.filter != TransactionsFilter.all && state.hasActivity)),
      isFilterActive: state.filter != TransactionsFilter.all,
      itemsByDay: failure != null
          ? const {}
          : txsByDay?.map(
              (day, transactions) => MapEntry(day, [
                for (final (index, tx) in transactions.indexed)
                  (_) => TransactionHistoryEntry(
                    tx,
                    flat: true,
                    showDivider: index < transactions.length - 1,
                    onDetailsClosed: cubit.refreshLabels,
                    key: ValueKey((
                      tx.walletTransaction?.walletId,
                      tx.txId,
                      tx.swap?.id,
                      tx.orderSwap?.localId,
                      tx.payjoin?.id,
                      tx.order?.orderId,
                    )),
                  ),
              ]),
            ),
      isSyncing: state.isSyncing,
      notice: ExchangeOrdersNotice.shows(state.exchangeOrders)
          ? const ExchangeOrdersNotice()
          : null,
      listHeader:
          showOngoingSwaps && ongoingSwaps != null && ongoingSwaps.isNotEmpty
          ? OngoingSwapsWidget(
              ongoingSwaps: ongoingSwaps,
              onDetailsClosed: cubit.refreshLabels,
              flat: true,
            )
          : null,
      onBack: () => context.pop(),
      onFilter: () => _showFilters(context, cubit),
      // The history reloads from the sync coordinator's completion signal.
      onRefresh: () => refreshWallets(context),
    );
  }
}
