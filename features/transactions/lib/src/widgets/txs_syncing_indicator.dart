import 'package:transactions/src/presentation/blocs/transactions_cubit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show WalletHistorySyncIndicator;
import 'package:transactions/src/presentation/transactions_localizations_x.dart';

class TxsSyncingIndicator extends StatelessWidget {
  const TxsSyncingIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    final isSyncing = context.select(
      (TransactionsCubit cubit) => cubit.state.isSyncing,
    );

    return WalletHistorySyncIndicator(
      isSyncing: isSyncing,
      label: context.loc.transactionListLoadingTransactions,
    );
  }
}
