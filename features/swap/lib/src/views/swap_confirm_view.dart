import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:fees/fees.dart';
import 'package:fees_feature/fee_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart'
    show MaterialLocalizations, ModalRoute, TimeOfDay;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, Network;
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/routes.dart';

import '../presentation/internal_swap_review.dart';
import '../presentation/swap_failure_l10n.dart';
import '../presentation/transfer_bloc.dart';
import '../presentation/transfer_confirm_error.dart';
import '../swap_l10n.dart';

class SwapConfirmView extends StatefulWidget {
  const SwapConfirmView({super.key});

  @override
  State<SwapConfirmView> createState() => _SwapConfirmPageState();
}

class _SwapConfirmPageState extends State<SwapConfirmView> {
  String? _attemptSwapId;
  String? _attemptOrderId;
  bool _detailsOpen = false;
  bool _confirmArmed = false;
  bool _awaitingDetails = false;

  void _confirm(TransferState state) {
    if (_confirmArmed ||
        state.isConfirming ||
        state.showPaymentAnimations == null) {
      return;
    }
    _confirmArmed = true;
    final swap = state.swap;
    final orderId = state.orderSwap?.localId;
    // A durable swap or order ID exists before funding is signed. Hand off at once so Status | Details can show "Sending lockup" instead of waiting for a broadcast the confirmation doesn't own.
    if (!state.isSameChainTransfer && (swap != null || orderId != null)) {
      _attemptSwapId = swap?.id;
      _attemptOrderId = orderId;
      _awaitingDetails = true;
    }
    context.read<TransferBloc>().add(const TransferEvent.confirmed());
    if (_awaitingDetails) _handOff(state);
  }

  /// Opens the status or details as soon as an operation ID is known. That ID is not proof of broadcast.
  void _handOff(TransferState state) {
    if (!_awaitingDetails) return;
    final swap = state.swap;
    final orderId = state.orderSwap?.localId ?? _attemptOrderId;
    final TransactionDetailsTarget? target = orderId != null
        ? TransactionDetailsTarget.orderSwap(orderId)
        : swap == null
        ? null
        : TransactionDetailsTarget.swap(swap.id, walletId: swap.walletId);
    if (target == null) return;
    _awaitingDetails = false;
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context);
    TransactionsNavigation.goToDetails(
      context,
      target,
      returnHome: true,
      view: state.showPaymentAnimations == false || reduced
          ? TransactionDetailsTab.details
          : TransactionDetailsTab.status,
    );
  }

  /// Opens the details from branches where they own the outcome and recovery actions.
  Future<void> _openDetails() async {
    if (_detailsOpen) return;
    setState(() => _detailsOpen = true);
    final state = context.read<TransferBloc>().state;
    final orderId = _attemptOrderId ?? state.orderSwap?.localId;
    final swap = state.swap;
    final TransactionDetailsTarget? target = orderId != null
        ? TransactionDetailsTarget.orderSwap(orderId)
        : swap == null
        ? null
        : TransactionDetailsTarget.swap(swap.id, walletId: swap.walletId);
    try {
      if (target == null) return;
      if (state.txId.isNotEmpty) {
        TransactionsNavigation.goToDetails(
          context,
          target,
          returnHome: true,
          view: TransactionDetailsTab.details,
        );
      } else {
        await TransactionsNavigation.openDetails(
          context,
          target,
          returnHome: true,
          view: TransactionDetailsTab.details,
        );
      }
    } finally {
      if (mounted) setState(() => _detailsOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.watch<TransferBloc>();
    final state = bloc.state;
    final copy = context.swapCopyForLocale;
    final swap = state.swap;
    final swapFailure = state.swapFailure;
    final canRetryRejectedPayin =
        bloc.canRetryRejectedOrderPayin &&
        state.txId.isEmpty &&
        swap?.status == SwapStatus.pending &&
        !(swap?.sendTxid?.isNotEmpty ?? false) &&
        swap?.refundTxid == null;
    final attemptId = _attemptSwapId;
    final sameAttempt =
        attemptId != null &&
        swap?.id == attemptId &&
        (_attemptOrderId == null ||
            state.orderSwap?.localId == _attemptOrderId);
    final requiresStatus =
        !state.isSameChainTransfer &&
        (state.txId.isNotEmpty ||
            (sameAttempt &&
                swap != null &&
                swap.status != SwapStatus.pending) ||
            (state.orderSwap?.hasFundsMoved ?? false) ||
            (swap?.pendingLockupTx?.isNotEmpty ?? false) ||
            swapFailure is SwapLockupPendingFailure ||
            (state.orderSwap?.localStatus ==
                    OrderSwapLocalStatus.broadcastUnknown &&
                !canRetryRejectedPayin));
    final errorMessage = transferConfirmErrorMessage(
      buildTransactionException: state.buildTransactionException,
      swapFailureMessage: swapFailure?.toTranslated(context),
      buildFailureMessage: copy.sendErrorBuildFailed,
      selectedCoinsUnavailableMessage: copy.sendErrorSelectedCoinsUnavailable,
      selectedCoinsInsufficientMessage: copy.sendErrorSelectedCoinsInsufficient,
      transactionChangedMessage: copy.sendErrorTransactionChanged,
    );
    final conversion = state.confirmedConversion;
    final review = transferReview(context, state);
    return BlocListener<TransferBloc, TransferState>(
      listenWhen: (previous, current) =>
          (previous.isConfirming && !current.isConfirming) ||
          (previous.txId.isEmpty && current.txId.isNotEmpty),
      listener: (context, state) {
        setState(() {
          _confirmArmed = false;
          if (state.txId.isEmpty) _awaitingDetails = false;
        });
        _handOff(state);
      },
      child: PopScope<Object?>(
        canPop: !requiresStatus,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && requiresStatus) _openDetails();
        },
        child: SwapConfirmPage(
          title: copy.swapConfirmTransferTitle,
          transferLabel: state.sendToExternal
              ? copy.coreScreensExternalTransfer
              : copy.coreScreensInternalTransfer,
          amount: state.formattedInputAmount,
          confirming: state.isConfirming,
          onBack: Navigator.canPop(context)
              ? () => Navigator.maybePop(context)
              : null,
          conversion: conversion == null
              ? null
              : copy.amountEnteredAtRate(
                  conversion.enteredText,
                  conversion.currencyCode,
                  MaterialLocalizations.of(context).formatTimeOfDay(
                    TimeOfDay.fromDateTime(conversion.quotedAt.toLocal()),
                    alwaysUse24HourFormat: true,
                  ),
                ),
          details: const SizedBox.shrink(),
          internalReview: review,
          reviewSign: state.sendToExternal
              ? BullAmountSign.debit
              : BullAmountSign.credit,
          reviewDestination: _externalDestination(context, state),
          reviewExtraRows: [
            if (state.isSameChainTransfer) _feePriority(context, state),
          ],
          error: errorMessage == null
              ? null
              : (title: copy.sendErrorBuildFailed, message: errorMessage),
          // An operation already in progress delegates its outcome to details.
          actionLabel: requiresStatus
              ? copy.swapContinueButton
              : canRetryRejectedPayin
              ? copy.retry
              : copy.coreScreensConfirmButton,
          onAction: requiresStatus
              ? _openDetails
              : _confirmArmed ||
                    state.isConfirming ||
                    state.fromWallet == null ||
                    state.showPaymentAnimations == null ||
                    (state.orderSwap != null && state.absoluteFees == null) ||
                    (!state.isSameChainTransfer && swap == null)
              ? null
              : () => _confirm(state),
          secondary: attemptId != null && !requiresStatus && swapFailure != null
              ? (label: copy.swapContinueButton, onPressed: _openDetails)
              : null,
        ),
      ),
    );
  }

  Widget _feePriority(BuildContext context, TransferState state) {
    final copy = context.swapCopyForLocale;
    final label = copy.coreScreensFeePriorityLabel;
    final value = feeSelectionRowLabel(
      context,
      ui: FeeUi.standard,
      selection: state.selectedFeeOption,
      customFee: state.customFee,
      fastestLabel: copy.sendFastFee,
    );
    return BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      displayWidget: BullTextLink(
        text: value,
        semanticsLabel: '$label: $value',
        textAlign: .end,
        onTap: () => _openFees(context),
      ),
    );
  }

  Widget? _externalDestination(BuildContext context, TransferState state) {
    if (!state.sendToExternal) return null;
    final copy = context.swapCopyForLocale;
    final address = state.swap?.receiveAddress;
    final from = state.fromWallet;
    if (address == null || address.isEmpty || from == null) return null;
    final label = copy.coreScreensToLabel;
    final text = bullShortIdentifier(address);
    final Network? network = from.isLiquid
        ? BitcoinNetwork.tryFromName(from.network.env.name)
        : LiquidNetwork.tryFromName(from.network.env.name);
    return BullTextLink(
      text: text,
      textAlign: .end,
      semanticsLabel: '$label: $text',
      onTap: () => AddressIdentifierSheet.show(
        context,
        title: label,
        address: address,
        network: network,
        copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
        copiedMessage: copy.copiedToClipboard,
        shareLabel: copy.swapReviewShare,
        explorerLabel: copy.swapReviewViewInExplorer,
        failureMessage: copy.oopsSomethingWentWrong,
      ),
    );
  }

  Future<void> _openFees(BuildContext context) async {
    final bloc = context.read<TransferBloc>();
    final selected = await BullBottomSheet.show(
      context: context,
      child: FeeOptionsModal(
        ui: FeeUi.standard,
        viewState: bloc,
        actions: bloc,
        defaultAbsoluteCustomFee: true,
        customFeeColors: FeeModalCustomFeeColors(
          tile: context.appColors.onSecondary,
          shadow: context.appColors.secondary,
          unselectedIcon: context.appColors.surface,
        ),
      ),
    );
    if (!context.mounted) return;
    final currentBloc = context.read<TransferBloc>();
    if (selected != null) {
      // Committing a preset clears any in-flight arm from custom typing.
      try {
        currentBloc.add(
          TransferEvent.feeOptionSelected(
            FeeSelectionName.fromString(selected),
          ),
        );
      } catch (e) {
        // Ignore invalid fee selection.
      }
    } else {
      // Dismissal finalizes the typed custom rate if any.
      currentBloc.add(const TransferEvent.customFeeFinalized());
    }
  }
}
