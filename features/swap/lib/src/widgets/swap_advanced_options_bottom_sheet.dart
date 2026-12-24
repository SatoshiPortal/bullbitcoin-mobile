import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart' show SwapAdvancedOptionsContent;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../presentation/transfer_bloc.dart';
import 'swap_coin_selection_bottom_sheet.dart';

class SwapAdvancedOptionsBottomSheet extends StatelessWidget {
  const SwapAdvancedOptionsBottomSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<TransferBloc>();
    final replaceByFee = context.select(
      (TransferBloc bloc) => bloc.state.replaceByFee,
    );

    return SwapAdvancedOptionsContent(
      rbfEnabled: replaceByFee,
      onRbfChanged: (value) =>
          bloc.add(TransferEvent.replaceByFeeChanged(value)),
      onSelectCoins: () {
        bloc.add(const TransferEvent.loadUtxos());
        context.pop();
        BullBottomSheet.show<void>(
          context: context,
          child: BlocProvider.value(
            value: bloc,
            child: const SwapCoinSelectionBottomSheet(),
          ),
        );
      },
      onClose: () => context.pop(),
    );
  }
}
