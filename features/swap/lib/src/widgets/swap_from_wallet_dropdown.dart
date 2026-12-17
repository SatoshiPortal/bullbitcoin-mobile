import 'package:swap_feature/src/swap_l10n.dart';
import 'package:swap_feature/src/domain/entities/swap_wallet.dart';
import 'package:swap_feature/src/presentation/transfer_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/pages.dart';

class SwapFromWalletDropdown extends StatelessWidget {
  const SwapFromWalletDropdown();

  @override
  Widget build(BuildContext context) {
    final wallets = context.select((TransferBloc bloc) => bloc.state.wallets);
    final selected = context.select(
      (TransferBloc bloc) => bloc.state.fromWallet,
    );
    final copy = context.swapCopyForLocale;
    return SwapWalletField<SwapWallet>(
      label: copy.swapFromLabel,
      selected: selected,
      loading: wallets.isEmpty,
      requiredMessage: copy.swapValidationSelectFromWallet,
      wallets: [
        for (final wallet in wallets.where((wallet) => wallet.signsLocally))
          (
            value: wallet,
            label: wallet.swapWalletLabel(context),
            logo: AssetImage(
              wallet.isLiquid
                  ? 'assets/logos/liquid.png'
                  : 'assets/logos/bitcoin.png',
            ),
          ),
      ],
      onChanged: (value) {
        final bloc = context.read<TransferBloc>();
        final to = bloc.state.toWallet;
        if (to != null) {
          bloc.add(TransferWalletsChanged(fromWallet: value, toWallet: to));
        }
      },
    );
  }
}
