import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transactions/src/presentation/blocs/transactions_cubit.dart';
import 'package:transactions/src/presentation/transaction_failure_l10n.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:transactions/src/ui/widgets/exchange_orders_notice.dart';
import 'package:transactions/src/ui/widgets/ongoing_swaps.dart';
import 'package:transactions/src/ui/widgets/transaction_history_entry.dart';

import '../transactions_navigation.dart';

class TransactionsScreen extends StatelessWidget {
  final Future<void> Function(BuildContext) refreshWallets;

  const TransactionsScreen({super.key, required this.refreshWallets});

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
      title: loc.transactionTitle,
      exportLabel: loc.exportTransactionsButton,
      loadingMessage: loc.transactionListLoadingTransactions,
      pendingLabel: loc.transactionListPending,
      todayLabel: loc.transactionListToday,
      yesterdayLabel: loc.transactionListYesterday,
      emptyMessage: loc.transactionListNoTransactions,
      errorMessage: failure,
      filters: [
        for (final filter in state.availableFilters)
          TransactionHistoryFilterData(
            title: switch (filter) {
              TransactionsFilter.all => loc.transactionFilterAll,
              TransactionsFilter.send => loc.transactionFilterSend,
              TransactionsFilter.receive => loc.transactionFilterReceive,
              TransactionsFilter.swap => loc.transactionFilterTransfer,
              TransactionsFilter.payjoin => loc.transactionFilterPayjoin,
              TransactionsFilter.sell => loc.transactionFilterSell,
              TransactionsFilter.buy => loc.transactionFilterBuy,
              TransactionsFilter.withdraw => loc.transactionFilterWithdraw,
              TransactionsFilter.pay => loc.transactionFilterPay,
              TransactionsFilter.funding => loc.transactionFilterFunding,
              TransactionsFilter.reward => loc.transactionFilterReward,
              TransactionsFilter.refund => loc.transactionFilterRefund,
            },
            isSelected: state.filter == filter,
            onTap: () => cubit.setFilter(filter),
          ),
      ],
      itemsByDay: failure != null
          ? const {}
          : txsByDay?.map(
              (day, transactions) => MapEntry(day, [
                for (final tx in transactions)
                  (rowContext) => TransactionHistoryEntry.data(
                    rowContext,
                    tx,
                    onDetailsClosed: cubit.refreshLabels,
                    rowKey: ValueKey((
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
      notice: const ExchangeOrdersNotice(),
      listHeader:
          showOngoingSwaps && ongoingSwaps != null && ongoingSwaps.isNotEmpty
          ? OngoingSwapsWidget(
              ongoingSwaps: ongoingSwaps,
              onDetailsClosed: cubit.refreshLabels,
            )
          : null,
      onBack: () => context.pop(),
      onExport: () => TransactionsNavigation.openExport(context),
      // The history reloads from the sync coordinator's completion signal.
      onRefresh: () => refreshWallets(context),
    );
  }
}
