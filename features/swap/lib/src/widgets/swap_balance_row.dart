import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart'
    show BitcoinUnit, ConvertAmount, FormatAmount;
import 'package:swap_pages/swap_pages.dart' show SwapAvailableBalance;
import 'package:swap_feature/src/swap_l10n.dart';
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
    final preferences = BullAmountScope.maybeOf(context)?.snapshot;
    final balanceSat = fromWallet?.balanceSat?.toInt();
    // "…" only while the wallets load; a balance still missing after that is
    // a failure, said plainly rather than shown as a load that never ends.
    final balance = balanceSat == null
        ? loading
              ? '…'
              : context.swapCopyForLocale.walletLoadFailed
        : preferences == null || !preferences.isReady || preferences.hideAmounts
        ? BullUiLocalizations.of(context).amountHidden
        : bitcoinUnit == BitcoinUnit.sats
        ? FormatAmount.sats(balanceSat)
        : FormatAmount.btc(ConvertAmount.satsToBtc(balanceSat));

    final maxAmountSat = context.select(
      (TransferBloc bloc) => bloc.state.maxAmountSat,
    );

    return SwapAvailableBalance(
      label: context.swapCopyForLocale.swapAvailableBalance,
      balance: balance,
      maxLabel: context.swapCopyForLocale.swapMaxButton,
      onMax: (maxAmountSat == null || maxAmountSat <= 0)
          ? null
          : () => context.read<TransferBloc>().add(
              const TransferEvent.maxSelected(),
            ),
    );
  }
}
