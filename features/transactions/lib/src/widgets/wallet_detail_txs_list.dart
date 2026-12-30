import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show WalletDetailHistory;
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:transactions/src/presentation/blocs/transactions_cubit.dart';
import 'package:transactions/src/presentation/transaction_failure_l10n.dart';
import 'package:transactions/src/domain/entities/transaction_history.dart';
import 'package:transactions/src/widgets/exchange_orders_notice.dart';
import 'package:transactions/src/widgets/transaction_history_entry.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class WalletDetailTxsList extends StatelessWidget {
  const WalletDetailTxsList({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocSelector<
      TransactionsCubit,
      TransactionsState,
      ({
        Map<int, List<Transaction>>? txsByDay,
        TransactionFailure? failure,
        ExchangeOrdersInHistory? exchangeOrders,
      })
    >(
      selector: (state) => (
        txsByDay: state.walletHistoryByDay,
        failure: state.failure,
        exchangeOrders: state.exchangeOrders,
      ),
      builder: (context, selected) {
        final refreshLabels = context.read<TransactionsCubit>().refreshLabels;
        final showsNotice = ExchangeOrdersNotice.shows(selected.exchangeOrders);

        return WalletDetailHistory<Transaction>(
          itemsByDay: selected.txsByDay,
          itemBuilder: (context, tx) => TransactionHistoryEntry(
            tx,
            onDetailsClosed: refreshLabels,
            walletScoped: true,
          ),
          loadingMessage: context.loc.transactionListLoadingTransactions,
          pendingLabel: context.loc.transactionListPending,
          todayLabel: context.loc.transactionListToday,
          yesterdayLabel: context.loc.transactionListYesterday,
          emptyMessage: context.loc.transactionListNoTransactions,
          header: showsNotice ? const ExchangeOrdersNotice() : null,
          errorMessage: selected.failure?.toTranslated(context),
        );
      },
    );
  }
}
