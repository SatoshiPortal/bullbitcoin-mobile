import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart'
    show
        FormState,
        Icon,
        IconButton,
        Icons,
        Scrollable,
        ScrollPositionAlignmentPolicy;
import 'package:send/send.dart';
import 'package:spend/legacy_exceptions.dart';

import '../presentation/swap_failure_l10n.dart';
import '../presentation/transfer_bloc.dart';
import '../swap_l10n.dart';
import '../widgets/swap_advanced_options_bottom_sheet.dart';
import '../widgets/swap_amount_input.dart';
import '../widgets/swap_balance_row.dart';
import '../widgets/swap_external_address_input.dart';
import '../widgets/swap_from_wallet_dropdown.dart';
import '../widgets/swap_to_wallet_dropdown.dart';

class SwapView extends StatefulWidget {
  const SwapView({super.key});

  @override
  SwapPageState createState() => SwapPageState();
}

class SwapPageState extends State<SwapView> {
  final _formKey = GlobalKey<FormState>();
  final _errorKey = GlobalKey();
  final _amountController = TextEditingController();
  final _amountNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _amountController.text = context.read<TransferBloc>().state.amount;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _amountNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.watch<TransferBloc>();
    final state = bloc.state;
    final copy = context.swapCopyForLocale;
    final from = state.fromWallet;
    final to = state.toWallet;
    final disabled =
        state.isStarting ||
        state.isCreatingSwap ||
        state.continueClicked ||
        state.hasAmountError ||
        !state.amountEntryValid ||
        state.inputAmountSat <= 0;
    final swapFailure = state.swapFailure ?? state.startError;
    final creationError = state.swapCreationException;

    return MultiBlocListener(
      listeners: [
        BlocListener<TransferBloc, TransferState>(
          listenWhen: (previous, current) => previous.amount != current.amount,
          listener: (context, state) {
            if (state.amount != _amountController.text) {
              _amountController.text = state.amount;
            }
          },
        ),
        BlocListener<TransferBloc, TransferState>(
          // Continue is pinned, so a failure below the fold would go unseen.
          listenWhen: (previous, current) =>
              (current.swapCreationException != null ||
                  current.swapFailure != null ||
                  current.startError != null) &&
              (current.swapCreationException !=
                      previous.swapCreationException ||
                  current.swapFailure != previous.swapFailure ||
                  current.startError != previous.startError),
          listener: (context, state) => _revealError(),
        ),
      ],
      child: SwapPage(
        title: copy.swapTransferTitle,
        doneLabel: copy.doneButton,
        formKey: _formKey,
        loading: state.isStarting || state.isCreatingSwap,
        description: copy.swapInfoDescription,
        transferMode: (
          label: state.sendToExternal
              ? copy.swapExternalTransferLabel
              : copy.swapInternalTransferTitle,
          value: state.sendToExternal,
          onChanged: (value) =>
              bloc.add(TransferEvent.sendToExternalToggled(value)),
        ),
        from: const SwapFromWalletDropdown(),
        to: state.sendToExternal
            ? const Column(children: [Gap(12), SwapExternalAddressInput()])
            : Column(
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: copy.swapReverseDirectionTooltip,
                      icon: Icon(
                        Icons.swap_vert,
                        color: context.appColors.primary,
                      ),
                      onPressed:
                          from != null &&
                              to != null &&
                              !state.sendingOff &&
                              !to.isDestination &&
                              to.canSend &&
                              !(state.receivingOff && from.isBitcoin)
                          ? () => bloc.add(
                              TransferEvent.walletsChanged(
                                fromWallet: to,
                                toWallet: from,
                              ),
                            )
                          : null,
                    ),
                  ),
                  const SwapToWalletDropdown(),
                ],
              ),
        amount: SwapAmountInput(
          amountController: _amountController,
          focusNode: _amountNode,
        ),
        balance: const SwapBalanceRow(),
        consolidation: state.consolidationRequired
            ? Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: BullAlertCard(
                  title: copy.consolidationRequiredTitle,
                  onTap: () {
                    final walletId = bloc.state.fromWallet?.id;
                    if (walletId != null) {
                      context.pushNamed(
                        ConsolidationRoute.consolidation.name,
                        pathParameters: {'walletId': walletId},
                      );
                    }
                  },
                ),
              )
            : null,
        error: swapFailure == null && creationError == null
            ? null
            : Text(
                swapFailure?.toTranslated(context) ??
                    (creationError is InsufficientFundsSwapException
                        ? copy.swapInsufficientFunds
                        : copy.sendErrorSwapCreationFailed),
                key: _errorKey,
                style: context.bullType.label.copyWith(
                  color: context.appColors.error,
                ),
                maxLines: 4,
              ),
        feeMode: state.shouldShowReceiveExactAmount
            ? (
                label: state.receiveExactAmount
                    ? copy.swapReceiveExactAmountLabel
                    : copy.swapSubtractFeesLabel,
                value: state.receiveExactAmount,
                // Max drains the wallet; an exact receivable amount can't be honored.
                onChanged: state.isMaxSelected
                    ? null
                    : (value) => bloc.add(
                        TransferEvent.receiveExactAmountToggled(value),
                      ),
              )
            : null,
        advanced: state.shouldShowAdvancedOptions
            ? (
                label: copy.sendAdvancedOptions,
                onPressed: () => BullBottomSheet.show(
                  context: context,
                  child: BlocProvider.value(
                    value: bloc,
                    child: const SwapAdvancedOptionsBottomSheet(),
                  ),
                ),
              )
            : null,
        continueLabel: copy.swapContinueButton,
        onContinue: disabled
            ? null
            : () {
                final form = _formKey.currentState;
                if (form == null || !form.validate()) return;
                bloc.add(TransferEvent.swapCreated(_amountController.text));
              },
      ),
    );
  }

  void _revealError() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final errorContext = _errorKey.currentContext;
      if (errorContext == null) return;
      Scrollable.ensureVisible(
        errorContext,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: const Duration(milliseconds: 200),
      );
    });
  }
}
