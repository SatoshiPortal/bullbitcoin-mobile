import 'package:intl/intl.dart';
import 'package:bull_ui/pages.dart';
import 'package:receive/src/ui/receive_localizations.dart';
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/presentation/receive_failure_l10n.dart';
import 'package:receive/src/presentation/receive_navigation.dart';
import 'package:receive/src/ui/widgets/receive_amount_input.dart';
import 'package:receive/src/ui/widgets/receive_advanced_settings.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class ReceiveAmountScreen extends StatefulWidget {
  const ReceiveAmountScreen({
    super.key,
    this.onContinueNavigation,
    this.openPayjoinSettings,
  });
  final Function? onContinueNavigation;
  final void Function(BuildContext)? openPayjoinSettings;

  @override
  State<ReceiveAmountScreen> createState() => _ReceiveAmountScreenState();
}

class _ReceiveAmountScreenState extends State<ReceiveAmountScreen> {
  final _amountNode = FocusNode();

  @override
  void dispose() {
    _amountNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ReceiveBloc>().state;
    final loc = context.loc;
    final limits = state.swapLimits;
    final numbers = NumberFormat.decimalPattern(loc.localeName);
    final showLimits = state.lightningLimits.requiresBounds && limits != null;
    final outsideLimits =
        state.isInputAmountBelowLimit || state.isInputAmountAboveLimit;
    final failure =
        state.admissionFailure ??
        (state.hasAmountInputFailure ? null : state.failure);
    final valid = state.isLightning
        ? state.canCreateInvoice
        : state.canConfirmAmount;
    return BlocListener<ReceiveBloc, ReceiveState>(
      listenWhen: (previous, current) =>
          previous.type == current.type &&
          current.canConfirmAmount &&
          ((previous.creatingSwap &&
                  !current.creatingSwap &&
                  current.getSwap != null &&
                  current.failure == null) ||
              (current.type != ReceiveType.lightning &&
                  (previous.confirmedAmountSat != current.confirmedAmountSat ||
                      previous.confirmedConversion !=
                          current.confirmedConversion))),
      listener: (context, state) {
        widget.onContinueNavigation?.call() ?? context.pop();
      },
      child: ReceiveAmountView(
        amountLabel: loc.amountLabel,
        amountInput: ReceiveAmountInput(focusNode: _amountNode, inCard: true),
        limits: showLimits
            ? loc.receiveLimits(
                numbers.format(limits.min),
                numbers.format(limits.max),
              )
            : null,
        limitWarning:
            showLimits &&
                state.amountEntryValid &&
                !state.hasAmountInputFailure &&
                state.inputAmount.isNotEmpty &&
                outsideLimits
            ? (state.isInputAmountBelowLimit
                  ? loc.receiveBelowMinimum(numbers.format(limits.min))
                  : loc.receiveAboveMaximum(numbers.format(limits.max)))
            : null,
        settlement: state.wallet?.isLiquid == true
            ? loc.receiveArrivesAsLiquid
            : null,
        failure: failure?.toTranslated(context),
        advancedSettings: ReceiveAdvancedSettingsLink(
          openPayjoinSettings: widget.openPayjoinSettings,
        ),
        continueLabel: state.creatingSwap
            ? loc.receiveCreatingInvoice
            : state.isLightning
            ? loc.receiveCreateInvoice
            : loc.receiveContinue,
        onContinue: !valid || state.creatingSwap || state.hasAmountInputFailure
            ? null
            : () {
                final bloc = context.read<ReceiveBloc>();
                if (canReuseConfirmedReceiveDetails(bloc.state)) {
                  widget.onContinueNavigation?.call() ?? context.pop();
                } else {
                  bloc.add(const ReceiveAmountConfirmed());
                }
              },
      ),
    );
  }
}
