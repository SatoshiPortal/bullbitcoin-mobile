import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:swaps/swaps.dart' show ChainSwap;
import 'package:swap_feature/src/presentation/transfer_bloc.dart';
import 'package:swap_feature/src/presentation/internal_ark_transfer_cubit.dart';
import 'package:swap_feature/src/views/swap_confirm_view.dart';
import 'package:swap_feature/src/views/internal_transfer_view.dart';
import 'package:transactions/routes.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

enum TransferRoute {
  swap('/swap'),
  confirmSwap('/swap/confirm');

  final String path;

  const TransferRoute(this.path);
}

/// Cross-chain attempts own their navigation in the confirmation page.
bool shouldNavigateOnTransferBroadcast(
  TransferState previous,
  TransferState current,
) =>
    previous.txId.isEmpty &&
    current.txId.isNotEmpty &&
    current.isSameChainTransfer;

/// Where a broadcast same-chain transfer hands off: its transaction, in the
/// wallet that sent it. Swappable transfers are the confirmation page's.
({String txId, String walletId})? sameChainTransferBroadcast(
  TransferState state,
) {
  final walletId = state.fromWallet?.id;
  if (!state.isSameChainTransfer || state.txId.isEmpty || walletId == null) {
    return null;
  }
  return (txId: state.txId, walletId: walletId);
}

typedef TransferPresets = ({
  String fromWalletId,
  String toWalletId,
  bool max,
  bool review,
});

class SwapRouter {
  static TransferStarted _started(Object? extra) => switch (extra) {
    final TransferPresets p => TransferStarted(
      fromWalletId: p.fromWalletId,
      toWalletId: p.toWalletId,
      max: p.max,
      review: p.review,
    ),
    _ => const TransferStarted(),
  };

  static GoRoute route({
    required TransferBloc Function() createTransfer,
    required InternalArkTransferCubit Function() createArk,
  }) => GoRoute(
    name: TransferRoute.swap.name,
    path: TransferRoute.swap.path,
    builder: (context, state) => BlocProvider(
      create: (_) => createTransfer()..add(_started(state.extra)),
      child: BlocListener<TransferBloc, TransferState>(
        listenWhen: (previous, current) =>
            previous.signedPsbt.isEmpty &&
            current.signedPsbt.isNotEmpty &&
            ((current.swap != null && current.swap is ChainSwap) ||
                current.isSameChainTransfer),
        listener: (context, state) async {
          final bloc = context.read<TransferBloc>();
          await context.pushNamed(TransferRoute.confirmSwap.name, extra: bloc);
          if (!bloc.isClosed && bloc.state.txId.isEmpty) {
            if (bloc.state.autoReview) {
              if (context.mounted && context.canPop()) context.pop();
              return;
            }
            bloc.add(const TransferEvent.amountEditingResumed());
          }
        },
        child: InternalTransferView(
          createArkCubit: createArk,
          hasPresets: state.extra is TransferPresets,
          review: switch (state.extra) {
            final TransferPresets p => p.review,
            _ => false,
          },
        ),
      ),
    ),
    routes: [
      GoRoute(
        name: TransferRoute.confirmSwap.name,
        path: TransferRoute.confirmSwap.path,
        builder: (context, state) {
          final bloc = state.extra;
          if (bloc is! TransferBloc) return const SizedBox.shrink();

          return BlocProvider.value(
            value: bloc,
            child: BlocListener<TransferBloc, TransferState>(
              listenWhen: shouldNavigateOnTransferBroadcast,
              listener: (context, state) {
                final broadcast = sameChainTransferBroadcast(state);
                if (broadcast == null) return;
                // The sending wallet indexes the transaction right after the
                // broadcast: open on the wait, never on a not-found.
                final reduced =
                    MediaQuery.disableAnimationsOf(context) ||
                    MediaQuery.reduceMotionOf(context);
                unawaited(
                  TransactionsNavigation.openDetails(
                    context,
                    TransactionDetailsTarget.wallet(
                      broadcast.txId,
                      walletId: broadcast.walletId,
                    ),
                    returnHome: true,
                    view: state.showPaymentAnimations == false || reduced
                        ? TransactionDetailsTab.details
                        : TransactionDetailsTab.status,
                    provenBroadcastIsLiquid: false,
                  ),
                );
              },
              child: const SwapConfirmView(),
            ),
          );
        },
      ),
    ],
  );
}
