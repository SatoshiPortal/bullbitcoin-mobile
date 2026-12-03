import 'package:address_view/address_view.dart' show AddressViewer;
import 'package:fees/fees.dart';
import 'package:swap_feature/src/ui/widgets/swap_confirmation_details.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:swap_feature/src/swap_l10n.dart';
import 'package:swap_feature/src/presentation/transfer_bloc.dart';
import 'package:swap_feature/src/presentation/swap_failure_l10n.dart';
import 'package:swap_feature/src/presentation/transfer_confirm_error.dart';
import 'package:fees_feature/fee_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:swaps/swaps.dart';
import 'package:swaps/order_swaps.dart';
import 'package:transactions/routes.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullBottomSheet,
        BullButton,
        BullFadingLinearProgress,
        BullOnchainSendInfoSection,
        BullText,
        BullTypographyX,
        Gap;

class SwapConfirmPage extends StatefulWidget {
  const SwapConfirmPage({super.key});

  @override
  State<SwapConfirmPage> createState() => _SwapConfirmPageState();
}

class _SwapConfirmPageState extends State<SwapConfirmPage> {
  String? _attemptSwapId;
  String? _attemptOrderId;
  bool _detailsOpen = false;
  bool _confirmArmed = false;
  bool _awaitingDetails = false;

  void _confirm(TransferState state) {
    // The path (animation or details) depends on the preference.
    if (_confirmArmed ||
        state.isConfirming ||
        state.showPaymentAnimations == null) {
      return;
    }
    _confirmArmed = true;
    final swap = state.swap;
    final orderId = state.orderSwap?.localId;
    // A cross-chain transfer owns a durable identity — the swap id or the order
    // swap's — before its funding is even signed. The details can describe a
    // transfer that has not broadcast yet (their status stays on "Sending
    // lockup"), so the confirmation hands off at once instead of waiting for a
    // funding txid: that wait left the transfer without its Status | Details
    // bar until a broadcast this screen does not own had succeeded.
    if (!state.isSameChainTransfer && (swap != null || orderId != null)) {
      _attemptSwapId = swap?.id;
      _attemptOrderId = orderId;
      _awaitingDetails = true;
    }
    context.read<TransferBloc>().add(const TransferEvent.confirmed());
    if (_awaitingDetails) _handOff(state);
  }

  /// Opens the swap's transaction details as soon as the durable operation
  /// identity is known. With animations on the details open on the payment
  /// status, the bar owning both views; with them off, or reduced motion, they
  /// open on the details alone. No broadcast is required: an operation id is
  /// not proof of broadcast, and the status says so.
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
          ? TransactionDetailsView.details
          : TransactionDetailsView.status,
    );
  }

  /// Opens the swap's transaction details from the branches where the details
  /// own the outcome and its recovery actions.
  Future<void> _openDetails() async {
    if (_detailsOpen) return;
    setState(() => _detailsOpen = true);
    final bloc = context.read<TransferBloc>();
    final state = bloc.state;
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
          view: TransactionDetailsView.details,
        );
      } else {
        await TransactionsNavigation.openDetails(
          context,
          target,
          returnHome: true,
          view: TransactionDetailsView.details,
        );
      }
    } finally {
      if (mounted) setState(() => _detailsOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fromWallet = context.select(
      (TransferBloc bloc) => bloc.state.fromWallet,
    );
    final toWallet = context.select((TransferBloc bloc) => bloc.state.toWallet);
    final swap = context.select((TransferBloc bloc) => bloc.state.swap);
    final formattedInputAmount = context.select(
      (TransferBloc bloc) => bloc.state.formattedInputAmount,
    );
    final formattedConfirmedAmountBitcoin = formattedInputAmount;

    final swapFailure = context.select(
      (TransferBloc bloc) => bloc.state.swapFailure,
    );
    final buildTransactionException = context.select(
      (TransferBloc bloc) => bloc.state.buildTransactionException,
    );
    final absoluteFeesFormatted = context.select(
      (TransferBloc bloc) => bloc.state.absoluteFeesFormatted,
    );
    final isConfirming = context.select(
      (TransferBloc bloc) => bloc.state.isConfirming,
    );
    final sendToExternal = context.select(
      (TransferBloc bloc) => bloc.state.sendToExternal,
    );
    final transferReady = context.select(
      (TransferBloc bloc) =>
          bloc.state.isSameChainTransfer || bloc.state.swap != null,
    );
    final state = context.watch<TransferBloc>().state;
    final canRetryRejectedPayin =
        context.read<TransferBloc>().canRetryRejectedOrderPayin &&
        state.txId.isEmpty &&
        state.swap?.status == SwapStatus.pending &&
        !(state.swap?.sendTxid?.isNotEmpty ?? false) &&
        state.swap?.refundTxid == null;
    final attemptId = _attemptSwapId;
    final currentSwap = state.swap;
    final sameAttempt =
        attemptId != null &&
        currentSwap?.id == attemptId &&
        (_attemptOrderId == null ||
            state.orderSwap?.localId == _attemptOrderId);
    final requiresStatus =
        !state.isSameChainTransfer &&
        (state.txId.isNotEmpty ||
            (sameAttempt &&
                currentSwap != null &&
                currentSwap.status != SwapStatus.pending) ||
            (state.orderSwap?.hasFundsMoved ?? false) ||
            (currentSwap?.pendingLockupTx?.isNotEmpty ?? false) ||
            state.swapFailure is SwapLockupPendingFailure ||
            (state.orderSwap?.localStatus ==
                    OrderSwapLocalStatus.broadcastUnknown &&
                !canRetryRejectedPayin));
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
          if (didPop) return;
          if (requiresStatus) _openDetails();
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(context.swapCopyForLocale.swapConfirmTransferTitle),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(3),
              child: BullFadingLinearProgress(
                height: 3,
                trigger: isConfirming,
                backgroundColor: context.appColors.onPrimary,
                foregroundColor: context.appColors.primary,
              ),
            ),
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 24,
                ),
                child: Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    const Gap(8),
                    // The review header of the send pages: what
                    // kind of transfer, then the amount.
                    Text(
                      sendToExternal
                          ? context
                                .swapCopyForLocale
                                .coreScreensExternalTransfer
                          : context
                                .swapCopyForLocale
                                .coreScreensInternalTransfer,
                      textAlign: TextAlign.center,
                      style: context.bullType.body.copyWith(
                        color: context.appColors.textMuted,
                      ),
                    ),
                    const Gap(4),
                    BullText(
                      formattedConfirmedAmountBitcoin,
                      textAlign: TextAlign.center,
                      style: context.bullType.headline,
                      color: context.appColors.text,
                    ),
                    if (context.select(
                          (TransferBloc bloc) => bloc.state.confirmedConversion,
                        )
                        case final conversion?)
                      Text(
                        context.swapCopyForLocale.amountEnteredAtRate(
                          conversion.enteredText,
                          conversion.currencyCode,
                          MaterialLocalizations.of(context).formatTimeOfDay(
                            TimeOfDay.fromDateTime(
                              conversion.quotedAt.toLocal(),
                            ),
                            alwaysUse24HourFormat: true,
                          ),
                        ),
                        style: context.bullType.label.copyWith(
                          color: context.appColors.textMuted,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    const Gap(40),
                    BlocSelector<TransferBloc, TransferState, bool>(
                      selector: (state) => state.isSameChainTransfer,
                      builder: (context, isSameChainTransfer) {
                        if (fromWallet == null) {
                          return const SizedBox.shrink();
                        }
                        if (isSameChainTransfer) {
                          final formattedFiatEquivalent = context.select((
                            TransferBloc bloc,
                          ) {
                            final amount = bloc.state.inputAmountSat;
                            final rate = bloc.state.exchangeRate;
                            final currency =
                                bloc.state.fiatCurrencyCode ?? 'CAD';
                            if (rate == null) return '';
                            final fiatAmount = amount * rate / 100000000;
                            return '${fiatAmount.toStringAsFixed(2)} $currency';
                          });
                          final selectedFeeOption = context.select(
                            (TransferBloc bloc) => bloc.state.selectedFeeOption,
                          );
                          final customFee = context.select(
                            (TransferBloc bloc) => bloc.state.customFee,
                          );
                          final selectedFeeOptionTitle = feeSelectionRowLabel(
                            context,
                            ui: FeeUi.standard,
                            selection: selectedFeeOption,
                            customFee: customFee,
                            fastestLabel: context.swapCopyForLocale.sendFastFee,
                          );
                          final toWalletLabel = context.select(
                            (TransferBloc bloc) =>
                                bloc.state.toWallet?.swapWalletLabel(context) ??
                                '',
                          );
                          return BullOnchainSendInfoSection(
                            labels: context.swapCopyForLocale.onchainSendLabels,
                            sendWalletLabel: fromWallet.swapWalletLabel(
                              context,
                            ),
                            addressBuilder: (style, color) => AddressViewer(
                              toWalletLabel,
                              style: style,
                              color: color,
                            ),
                            formattedBitcoinAmount:
                                formattedConfirmedAmountBitcoin,
                            formattedFiatEquivalent: formattedFiatEquivalent,
                            absoluteFees: absoluteFeesFormatted,
                            selectedFeeOptionTitle: selectedFeeOptionTitle,
                            onFeePriorityTap: () {
                              final bloc = context.read<TransferBloc>();
                              BullBottomSheet.show(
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
                              ).then((selected) {
                                if (!context.mounted) return;
                                final bloc = context.read<TransferBloc>();
                                if (selected != null) {
                                  // Preset picked — commit it. The
                                  // event handler clears any in-flight
                                  // arm from custom typing.
                                  try {
                                    final fee = FeeSelectionName.fromString(
                                      selected,
                                    );
                                    bloc.add(
                                      TransferEvent.feeOptionSelected(fee),
                                    );
                                  } catch (e) {
                                    // Ignore invalid fee selection
                                  }
                                } else {
                                  // User dismissed the modal (tap
                                  // outside, back, swipe). Finalize the
                                  // typed custom rate if any. Replaces
                                  // the old "Confirm Custom Fee" button.
                                  bloc.add(
                                    const TransferEvent.customFeeFinalized(),
                                  );
                                }
                              });
                            },
                          );
                        } else {
                          if (swap == null) {
                            return const SizedBox.shrink();
                          }
                          final receiveWalletLabel = sendToExternal
                              ? null
                              : toWallet?.swapWalletLabel(context);
                          return SwapConfirmationDetails(
                            sendWalletLabel: fromWallet.swapWalletLabel(
                              context,
                            ),
                            receiveWalletLabel: receiveWalletLabel,
                            formattedBitcoinAmount:
                                formattedConfirmedAmountBitcoin,
                            swap: swap,
                            fiatOf: state.formattedFiatOf,
                            showFeeWarnings: state.orderSwap == null,
                          );
                        }
                      },
                    ),
                    const Gap(24),
                    _SwapConfirmationError(
                      errorMessage: transferConfirmErrorMessage(
                        buildTransactionException: buildTransactionException,
                        swapFailureMessage: swapFailure?.toTranslated(context),
                        buildFailureMessage:
                            context.swapCopyForLocale.sendErrorBuildFailed,
                        selectedCoinsUnavailableMessage: context
                            .swapCopyForLocale
                            .sendErrorSelectedCoinsUnavailable,
                        selectedCoinsInsufficientMessage: context
                            .swapCopyForLocale
                            .sendErrorSelectedCoinsInsufficient,
                        transactionChangedMessage: context
                            .swapCopyForLocale
                            .sendErrorTransactionChanged,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BullButton.primary(
                    // A swap whose funding is already on its way has
                    // a details target but no handoff yet (no txid):
                    // continue there instead of offering a status
                    // button for a payment that is still running.
                    label: requiresStatus
                        ? context.swapCopyForLocale.swapContinueButton
                        : canRetryRejectedPayin
                        ? context.swapCopyForLocale.retry
                        : context.swapCopyForLocale.coreScreensConfirmButton,
                    onPressed: requiresStatus
                        ? _openDetails
                        : _confirmArmed ||
                              isConfirming ||
                              fromWallet == null ||
                              state.showPaymentAnimations == null ||
                              !transferReady
                        ? null
                        : () => _confirm(state),
                  ),
                  if (attemptId != null &&
                      !requiresStatus &&
                      swapFailure != null) ...[
                    const Gap(8),
                    BullButton.secondary(
                      label: context.swapCopyForLocale.swapContinueButton,
                      onPressed: _openDetails,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SwapConfirmationError extends StatelessWidget {
  const _SwapConfirmationError({required this.errorMessage});

  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    if (errorMessage case final message?) {
      return Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          children: [
            BullText(
              context.swapCopyForLocale.sendErrorBuildFailed,
              style: context.bullType.body.copyWith(
                fontWeight: FontWeight.w500,
              ),
              color: context.appColors.error,
              maxLines: 5,
              textAlign: .center,
            ),
            const Gap(8),
            BullText(
              message,
              style: context.bullType.body,
              color: context.appColors.error,
              maxLines: 5,
              textAlign: .center,
            ),
            const Gap(8),
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
