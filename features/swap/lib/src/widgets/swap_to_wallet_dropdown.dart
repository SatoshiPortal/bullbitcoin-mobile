import 'package:swap_feature/src/swap_l10n.dart';
import 'package:swap_feature/src/domain/entities/swap_wallet.dart';
import 'package:swap_feature/src/presentation/transfer_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/pages.dart';

class SwapToWalletDropdown extends StatelessWidget {
  const SwapToWalletDropdown();

  @override
  Widget build(BuildContext context) {
    final wallets = context.select((TransferBloc bloc) => bloc.state.wallets);
    final selected = context.select((TransferBloc bloc) => bloc.state.toWallet);
    final copy = context.swapCopyForLocale;
    return SwapWalletField<SwapWallet>(
      label: copy.swapToLabel,
      selected: selected,
      loading: wallets.isEmpty,
      requiredMessage: copy.swapValidationSelectToWallet,
      wallets: [
        for (final wallet in wallets)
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
        final from = bloc.state.fromWallet;
        if (from != null) {
          bloc.add(TransferWalletsChanged(fromWallet: from, toWallet: value));
        }
      },
    );
  }
}
