import 'package:transactions/src/presentation/blocs/transactions_cubit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/pages.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';

class TxsSyncingIndicator extends StatelessWidget {
  const TxsSyncingIndicator({super.key, this.fieldManual = false});

  final bool fieldManual;

  @override
  Widget build(BuildContext context) {
    final isSyncing = context.select(
      (TransactionsCubit cubit) => cubit.state.isSyncing,
    );

    return WalletHistorySyncIndicator(
      isSyncing: isSyncing,
      fieldManual: fieldManual,
      label: fieldManual
          ? context.loc.transactionListLoadingTransactions
          : null,
    );
  }
}
