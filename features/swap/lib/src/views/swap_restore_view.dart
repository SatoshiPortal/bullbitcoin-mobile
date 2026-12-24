import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart'
    show SwapRestoreKind, SwapRestorePage, SwapRestoreRowData;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:swaps/swaps.dart';

import '../presentation/swap_restore_cubit.dart';
import '../presentation/swaps_failure_l10n.dart';
import '../swap_feature.dart';
import '../swap_l10n.dart';

class SwapRestoreView extends StatelessWidget {
  const SwapRestoreView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SwapRestoreCubit>().state;
    return SwapRestorePage(
      onBack: () => context.pop(),
      loading:
          state.status == SwapRestoreStatus.initial ||
          state.status == SwapRestoreStatus.loading,
      error: state.status == SwapRestoreStatus.error
          ? state.error?.toTranslated(context) ?? context.loc.swapRestoreFailed
          : null,
      actionableCount: state.actionableCount,
      recoverable: [
        for (final swap in state.recoverableSwaps) _row(context, swap),
      ],
      others: [for (final swap in state.otherSwaps) _row(context, swap)],
    );
  }

  SwapRestoreRowData _row(BuildContext context, RestorableSwap restorable) {
    final swap = restorable.swap;
    return SwapRestoreRowData(
      kind: switch (swap.kind) {
        RestoredSwapKind.lightningSend => SwapRestoreKind.lightningSend,
        RestoredSwapKind.lightningReceive => SwapRestoreKind.lightningReceive,
        RestoredSwapKind.crossChain => SwapRestoreKind.crossChain,
      },
      shortId: swap.id.length > 12 ? '${swap.id.substring(0, 12)}…' : swap.id,
      amountSat: swap.amountSat,
      date: swap.createdAt,
      onRescue: restorable.isRescuable
          ? () => SwapNavigation.openRescue(context, restorable)
          : null,
    );
  }
}
