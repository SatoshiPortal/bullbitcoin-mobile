import 'dart:async';

import 'package:address_view/address_view.dart' show AddressViewer;
import 'package:bull_logger/bull_logger.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:fees/fees.dart';
import 'package:fees_feature/fee_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart'
    show MaterialLocalizations, ModalRoute, TimeOfDay;
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/routes.dart';

import '../domain/transfer_source.dart';
import '../presentation/swap_failure_l10n.dart';
import '../presentation/transfer_bloc.dart';
import '../presentation/transfer_confirm_error.dart';
import '../swap_l10n.dart';
import '../widgets/swap_confirmation_details.dart';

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
    final externalSource = state.fromWallet?.source;
    if (externalSource != null) {
      unawaited(_payExternal(state, externalSource));
      return;
    }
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
  Future<void> _payExternal(TransferState state, TransferSource source) async {
    final target = state.isSameChainTransfer
        ? state.receiveAddress
        : state.swap?.paymentAddress;
    final amountSat = BigInt.from(
      state.isSameChainTransfer
          ? state.confirmedAmountSat
          : (state.swap?.paymentAmount ?? state.confirmedAmountSat),
    );
    if (target == null || target.isEmpty) {
      if (mounted) setState(() => _confirmArmed = false);
      return;
    }
    final txid = await source.pay(
      context,
      address: target,
      amountSat: amountSat,
    );
    if (!mounted) return;
    if (txid == null || txid.isEmpty) {
      log.info('[SwapConfirm] external source payment cancelled');
      setState(() => _confirmArmed = false);
      return;
    }
    final swap = state.swap;
    final orderId = state.orderSwap?.localId;
    if (!state.isSameChainTransfer && (swap != null || orderId != null)) {
      _attemptSwapId = swap?.id;
      _attemptOrderId = orderId;
      _awaitingDetails = true;
    }
    context.read<TransferBloc>().add(
      TransferEvent.confirmed(externalTxId: txid),
    );
  }

  String _detailsWalletId(TransferState state, Swap swap) =>
      state.fromWallet?.isSource == true
      ? switch (swap) {
          ChainSwap(:final receiveWalletId) => receiveWalletId ?? '',
          _ => '',
        }
      : swap.walletId;

  void _handOff(TransferState state) {
    if (!_awaitingDetails) return;
    final swap = state.swap;
    final orderId = state.orderSwap?.localId ?? _attemptOrderId;
    final TransactionDetailsTarget? target = orderId != null
        ? TransactionDetailsTarget.orderSwap(orderId)
        : swap == null
        ? null
        : TransactionDetailsTarget.swap(
            swap.id,
            walletId: _detailsWalletId(state, swap),
          );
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
        : TransactionDetailsTarget.swap(
            swap.id,
            walletId: _detailsWalletId(state, swap),
          );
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
          details: _details(context, state),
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

  Widget _details(BuildContext context, TransferState state) {
    final from = state.fromWallet;
    if (from == null) return const SizedBox.shrink();
    final copy = context.swapCopyForLocale;
    final to = state.toWallet?.swapWalletLabel(context);
    if (state.isSameChainTransfer) {
      if (from.isSource) {
        final rows = [
          (copy.coreScreensFromLabel, from.swapWalletLabel(context)),
          (copy.coreScreensToLabel, to ?? ''),
          (copy.coreScreensAmountLabel, state.formattedInputAmount),
        ];
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) Container(height: 1, color: context.appColors.border),
                BullConfirmationRow(
                  title: rows[i].$1,
                  details: BullText(
                    rows[i].$2,
                    style: context.bullType.body.copyWith(
                      color: context.appColors.text,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      }
      final rate = state.exchangeRate;
      final currency = state.fiatCurrencyCode ?? 'CAD';
      final fiat = rate == null
          ? ''
          : '${(state.inputAmountSat * rate / 100000000).toStringAsFixed(2)} $currency';
      return BullOnchainSendInfoSection(
        labels: copy.onchainSendLabels,
        sendWalletLabel: from.swapWalletLabel(context),
        addressBuilder: (style, color) =>
            AddressViewer(to ?? '', style: style, color: color),
        formattedBitcoinAmount: state.formattedInputAmount,
        formattedFiatEquivalent: fiat,
        absoluteFees: state.absoluteFeesFormatted,
        selectedFeeOptionTitle: feeSelectionRowLabel(
          context,
          ui: FeeUi.standard,
          selection: state.selectedFeeOption,
          customFee: state.customFee,
          fastestLabel: copy.sendFastFee,
        ),
        onFeePriorityTap: () => _openFees(context),
      );
    }
    final swap = state.swap;
    if (swap == null) return const SizedBox.shrink();
    return SwapConfirmationDetails(
      sendWalletLabel: from.swapWalletLabel(context),
      receiveWalletLabel: state.sendToExternal ? null : to,
      formattedBitcoinAmount: state.formattedInputAmount,
      swap: swap,
      fiatOf: state.formattedFiatOf,
      showFeeWarnings: state.orderSwap == null,
      showSourceNetworkFee: !from.isSource,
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
