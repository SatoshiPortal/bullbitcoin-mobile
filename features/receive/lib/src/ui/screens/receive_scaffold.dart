import 'package:bull_ui/app_theme.dart';
import 'package:receive/src/domain/usecases/poll_receive_wallet_usecase.dart';
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/ui/widgets/receive_polling.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:receive/src/ui/receive_localizations.dart';
import 'package:receive/src/domain/receive_wallet.dart';
import 'package:receive/src/ui/widgets/receive_network_selection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart' show BullFadingLinearProgress, BullTopBar;
import 'package:go_router/go_router.dart';
import 'package:transactions/routes.dart';

/// A detected on-chain payment hands off to the transaction details as soon as
/// the wallet transaction exists: the details screen's fixed Status | Details
/// bar owns both views, the payment status and the real transaction. Reduced
/// motion and the payment animations preference open the details alone.
bool _detectedOnchainPayment(ReceiveState state) =>
    state.tx != null &&
    (state.type == ReceiveType.bitcoin || state.type == ReceiveType.liquid) &&
    !state.isPayjoinFlowOwningNavigation;

TransactionDetailsView _detailsView(ReceiveState state, bool reduced) =>
    state.showPaymentAnimations == false || reduced
    ? TransactionDetailsView.details
    : TransactionDetailsView.status;

class ReceiveScaffold extends StatelessWidget {
  const ReceiveScaffold({
    super.key,
    required this.child,
    required this.poll,
    required this.openHome,
    this.wallet,
  });

  final Widget child;
  final void Function(BuildContext) openHome;
  final ReceiveWallet? wallet;
  final PollReceiveWalletUsecase poll;

  @override
  Widget build(BuildContext context) {
    final target = context.select((ReceiveBloc bloc) {
      final state = bloc.state;
      if (state.type == ReceiveType.lightning) {
        // The receiving wallet is the swap's own; sync it while the invoice
        // awaits payment. No address reveal gates this, so a constant stands in.
        final swapWalletId =
            state.lightningSwap?.receiveWalletId ??
            state.orderSwap?.destinationWalletId;
        final hasSwap = state.lightningSwap != null || state.orderSwap != null;
        return (
          swapWalletId ?? state.wallet?.id,
          state.wallet?.isLiquid ?? false,
          hasSwap ? 0 : null,
        );
      }
      return (
        state.wallet?.id,
        state.wallet?.isLiquid ?? false,
        state.revealedAddressGeneration,
      );
    });
    return ReceivePolling(
      walletId: target.$1,
      isLiquid: target.$2,
      revealGeneration: target.$3,
      poll: poll,
      child: _buildScaffold(context),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    void onBack() {
      if (context.canPop()) {
        context.pop();
      } else {
        openHome(context);
      }
    }

    final selectedWallet = context.select(
      (ReceiveBloc bloc) => bloc.state.wallet,
    );
    // Lightning uses a Liquid settlement wallet; retain the entry's chain choices.
    final entryWallet = wallet;
    final selectionWallet = entryWallet == null
        ? null
        : selectedWallet != null &&
              selectedWallet.isLiquid == entryWallet.isLiquid
        ? selectedWallet
        : entryWallet;
    // Reduced motion and the payment animations preference open the details
    // alone; the details screen never builds a scene for a user who keeps
    // animations off.
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context);
    return BlocListener<ReceiveBloc, ReceiveState>(
      listenWhen: (previous, current) =>
          !_detectedOnchainPayment(previous) &&
          _detectedOnchainPayment(current),
      listener: (context, state) {
        final transaction = state.tx;
        if (transaction == null) return;
        TransactionsNavigation.goToDetails(
          context,
          TransactionDetailsTarget.wallet(
            transaction.txId,
            walletId: transaction.walletId,
          ),
          view: _detailsView(state, reduced),
        );
      },
      child: GestureDetector(
        onTap: () {
          FocusScope.of(context).unfocus();
        },
        behavior: .translucent,
        child: Scaffold(
          resizeToAvoidBottomInset: true,
          appBar: AppBar(
            forceMaterialTransparency: true,
            automaticallyImplyLeading: false,
            flexibleSpace: BullTopBar(
              title: context.loc.receiveTitle,
              onBack: onBack,
            ),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(3.0),
              child: BullFadingLinearProgress(
                trigger: context.select(
                  (ReceiveBloc bloc) => bloc.state.creatingSwap,
                ),
                backgroundColor: context.appColors.onPrimary,
                foregroundColor: context.appColors.primary,
              ),
            ),
          ),
          body: Column(
            crossAxisAlignment: .stretch,
            children: [
              ReceiveNetworkSelection(
                wallet: selectionWallet,
                network: selectedWallet?.network,
              ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}
