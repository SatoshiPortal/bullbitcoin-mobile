import 'package:bull_ui/bull_ui.dart' show BullBottomSheet;
import 'package:swap_pages/swap_pages.dart' show SwapAdvancedOptionsContent;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../presentation/transfer_bloc.dart';
import '../swap_l10n.dart';
import 'swap_coin_selection_bottom_sheet.dart';

class SwapAdvancedOptionsBottomSheet extends StatelessWidget {
  const SwapAdvancedOptionsBottomSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<TransferBloc>();
    final enabled = context.select(
      (TransferBloc bloc) => bloc.state.replaceByFee,
    );
    final copy = context.swapCopyForLocale;
    return SwapAdvancedOptionsContent(
      title: copy.sendAdvancedOptions,
      closeTooltip: MaterialLocalizations.of(context).closeButtonTooltip,
      rbfLabel: copy.sendReplaceByFeeActivated,
      rbfEnabled: enabled,
      onRbfChanged: (value) =>
          bloc.add(TransferEvent.replaceByFeeChanged(value)),
      selectCoinsLabel: copy.sendSelectCoinsManually,
      onSelectCoins: () {
        bloc.add(const TransferEvent.loadUtxos());
        BullBottomSheet.show(
          context: context,
          child: BlocProvider.value(
            value: bloc,
            child: const SwapCoinSelectionBottomSheet(),
          ),
        );
      },
      onClose: context.pop,
    );
  }
}
