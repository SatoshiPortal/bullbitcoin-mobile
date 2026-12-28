import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swaps/swaps.dart' show SwapAction;
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionDetailsAction;

/// Lets the user claim or refund a swap by hand while the app may still do it by
/// itself. Null when the swap holds nothing to claim or refund, such as a
/// Lightning payment that is paid or was never funded.
TransactionDetailsAction? swapRecoveryAction(
  BuildContext context,
  TransactionDetailsState state,
) {
  final swap = state.swap;
  if (swap == null || !swap.requiresAction) return null;
  final cubit = context.read<TransactionDetailsCubit>();
  void retry() {
    if (!cubit.retrySwap()) return;
    BullSnackBar.show(
      context,
      message: context.loc.transactionDetailSwapRetryStarted,
    );
  }

  final onPressed = state.retryingSwap ? null : retry;
  return switch (swap.nextAction) {
    SwapAction.claim => (kind: .retryClaim, onPressed: onPressed),
    SwapAction.refund => (kind: .retryRefund, onPressed: onPressed),
    SwapAction.coopSign || SwapAction.none => null,
  };
}
