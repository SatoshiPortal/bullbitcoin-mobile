import 'package:swap_pages/swap_pages.dart' show SwapAvailableBalance;
import 'package:swap_feature/src/presentation/transfer_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class SwapBalanceRow extends StatelessWidget {
  const SwapBalanceRow({super.key});

  @override
  Widget build(BuildContext context) {
    final fromWallet = context.select(
      (TransferBloc bloc) => bloc.state.fromWallet,
    );
    final bitcoinUnit = context.select(
      (TransferBloc bloc) => bloc.state.bitcoinUnit,
    );
    final loading = context.select(
      (TransferBloc bloc) => bloc.state.isStarting,
    );
    final maxAmountSat = context.select(
      (TransferBloc bloc) => bloc.state.maxAmountSat,
    );

    return SwapAvailableBalance(
      unit: bitcoinUnit,
      sats: fromWallet?.balanceSat?.toInt(),
      loading: loading,
      onMax: (maxAmountSat == null || maxAmountSat <= 0)
          ? null
          : () => context.read<TransferBloc>().add(
              const TransferEvent.maxSelected(),
            ),
    );
  }
}
