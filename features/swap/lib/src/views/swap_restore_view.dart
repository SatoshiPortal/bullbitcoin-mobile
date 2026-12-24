import 'package:swap_pages/swap_pages.dart'
    show SwapRestorePage, SwapRestoreRowData;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show FormatAmount;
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
      title: context.loc.swapRestoreTitle,
      onBack: () => context.pop(),
      loading:
          state.status == SwapRestoreStatus.initial ||
          state.status == SwapRestoreStatus.loading,
      error: state.status == SwapRestoreStatus.error
          ? state.error?.toTranslated(context) ?? context.loc.swapRestoreFailed
          : null,
      emptyLabel: context.loc.swapRestoreNoSwaps,
      actionableLabel: context.loc.swapRestoreActionable(state.actionableCount),
      recoverableTitle: context.loc.swapRestoreRecoverableSection,
      allTitle: context.loc.swapRestoreAllSection,
      recoverable: [
        for (final swap in state.recoverableSwaps) _row(context, swap),
      ],
      others: [for (final swap in state.otherSwaps) _row(context, swap)],
    );
  }

  SwapRestoreRowData _row(BuildContext context, RestorableSwap restorable) {
    final swap = restorable.swap;
    final date = swap.createdAt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final day = '${date.year}-${two(date.month)}-${two(date.day)}';
    final preferences = BullAmountScope.maybeOf(context)?.snapshot;
    final amount =
        preferences == null || !preferences.isReady || preferences.hideAmounts
        ? BullUiLocalizations.of(context).amountHidden
        : FormatAmount.sats(swap.amountSat);
    return SwapRestoreRowData(
      kind: switch (swap.kind) {
        RestoredSwapKind.lightningSend =>
          context.loc.swapRestoreKindLightningSend,
        RestoredSwapKind.lightningReceive =>
          context.loc.swapRestoreKindLightningReceive,
        RestoredSwapKind.crossChain => context.loc.swapRestoreKindCrossChain,
      },
      shortId: swap.id.length > 12 ? '${swap.id.substring(0, 12)}…' : swap.id,
      detail: swap.amountSat > 0 ? '$amount · $day' : day,
      completedLabel: context.loc.coreSwapsStatusCompleted,
      onRescue: restorable.isRescuable
          ? () => SwapNavigation.openRescue(context, restorable)
          : null,
    );
  }
}
