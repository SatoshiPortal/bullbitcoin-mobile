import 'package:bull_ui/pages.dart';

import 'dart:async';

import 'package:bull_exchange/src/buy/presentation/buy_accelerate_bloc.dart';
import 'package:bull_exchange/src/buy/presentation/buy_accelerate_flow.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/exchange_landing_navigation.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/widgets/flow_status_view.dart';
import 'package:exchange/steps.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton, BullSuccessScreen;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart'
    show BitcoinUnit, ConvertAmount, FormatAmount;

/// The accelerate flow's one screen: its page is a function of the flow
/// state and Back is an event the machine answers.
class AccelerateFlowShell extends StatefulWidget {
  const AccelerateFlowShell({super.key, required this.unit});

  final Stream<BitcoinUnit> unit;

  @override
  State<AccelerateFlowShell> createState() => _AccelerateFlowShellState();
}

class _AccelerateFlowShellState extends State<AccelerateFlowShell> {
  late final StreamSubscription<BitcoinUnit> _units;
  BitcoinUnit _unit = BitcoinUnit.btc;

  @override
  void initState() {
    super.initState();
    _units = widget.unit.listen((unit) {
      if (mounted) setState(() => _unit = unit);
    });
  }

  @override
  void dispose() {
    unawaited(_units.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<AccelerateFlowBloc, AccelerateFlowState>(
      listenWhen: (previous, current) =>
          current is AccelerateClosed && previous is! AccelerateClosed,
      listener: (context, state) {
        if (context.canPop()) {
          context.pop();
        } else {
          BullExchangeNavigation.goToDashboard(context);
        }
      },
      builder: (context, state) {
        final bloc = context.read<AccelerateFlowBloc>();
        return PopScope(
          canPop: state is AccelerateClosed,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) bloc.add(const AccelerateBackPressed());
          },
          child: accelerateViewFor(
            context,
            state,
            unit: _unit,
            onEvent: bloc.add,
          ),
        );
      },
    );
  }
}

/// The page of [state].
Widget accelerateViewFor(
  BuildContext context,
  AccelerateFlowState state, {
  required BitcoinUnit unit,
  required void Function(AccelerateFlowEvent event) onEvent,
}) {
  final title = context.loc.buyAccelerateTitle;
  void onBack() => onEvent(const AccelerateBackPressed());
  FlowAction back() => FlowAction(context.loc.cancel, onBack, primary: false);
  return switch (state) {
    AccelerateLoading(load: ContextFailed(:final problem)) => FlowStatusView(
      title: title,
      onBack: onBack,
      message: problem.toTranslated(context),
      isError: true,
      actions: [
        FlowAction(
          context.loc.retry,
          () => onEvent(const AccelerateRetryPressed()),
        ),
        back(),
      ],
    ),
    AccelerateLoading() => FlowStatusView(
      title: title,
      onBack: onBack,
      busy: true,
    ),
    AccelerateReady(:final quote) => AccelerateFeeView(
      quote: quote,
      unit: unit,
      onEvent: onEvent,
    ),
    AccelerateConfirming(:final quote, :final confirm) => switch (confirm) {
      ConfirmWriteRefused(:final refusal) => AccelerateFeeView(
        quote: quote,
        unit: unit,
        problem: refusal.toTranslated(context),
        onEvent: onEvent,
      ),
      ConfirmFailed(:final problem) => AccelerateFeeView(
        quote: quote,
        unit: unit,
        problem: problem.toTranslated(context),
        onEvent: onEvent,
      ),
      ConfirmUnverified(:final problem) => FlowStatusView(
        title: title,
        onBack: onBack,
        headline: context.loc.exchangeStepUnverified,
        message: problem.toTranslated(context),
        isError: true,
        actions: [
          FlowAction(
            context.loc.exchangeStepCheckAgain,
            () => onEvent(const AccelerateRetryPressed()),
          ),
          FlowAction(
            context.loc.exchangePaymentSentLeave,
            () => onEvent(const AccelerateBackPressed()),
            primary: false,
          ),
        ],
      ),
      ConfirmVerifying() => FlowStatusView(
        title: title,
        onBack: onBack,
        message: context.loc.exchangeStepVerifying,
        busy: true,
      ),
      ConfirmConfirming() ||
      ConfirmConfirmed() ||
      ConfirmSessionEnded() ||
      ConfirmLeft() => AccelerateFeeView(
        quote: quote,
        unit: unit,
        busy: true,
        onEvent: onEvent,
      ),
    },
    AccelerateDone() => BullSuccessScreen(
      title: context.loc.buyAccelerateTitle,
      icon: const ExchangeSuccessIcon(Icons.bolt),
      headline: context.loc.buyThatWasFast,
      message: Text(context.loc.buyAcceleratedMessage),
      onClose: () => onEvent(const AccelerateDonePressed()),
      actions: [
        BullButton.primary(
          label: context.loc.doneButton,
          uppercase: true,
          onPressed: () => onEvent(const AccelerateDonePressed()),
        ),
      ],
    ),
    AccelerateSessionEnded() => FlowStatusView(
      title: title,
      onBack: onBack,
      message: context.loc.exchangeFlowSessionEnded,
      isError: true,
      actions: [
        FlowAction(
          context.loc.closeDialogButton,
          () => onEvent(const AccelerateDonePressed()),
        ),
      ],
    ),
    AccelerateClosed() => FlowStatusView(
      title: title,
      onBack: onBack,
      busy: true,
    ),
  };
}

/// What the express payout costs, with Wait and Confirm express.
class AccelerateFeeView extends StatelessWidget {
  const AccelerateFeeView({
    super.key,
    required this.quote,
    required this.unit,
    required this.onEvent,
    this.problem,
    this.busy = false,
  });

  final AccelerateQuote quote;
  final BitcoinUnit unit;
  final void Function(AccelerateFlowEvent event) onEvent;
  final String? problem;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final fee = quote.fee;
    return ExchangeAcceleratePage(
      copy: (
        title: context.loc.buyAccelerateTitle,
        headline: context.loc.buyAccelerateHeadline,
        message: context.loc.buyAccelerateMessage,
        feeRate: context.loc.buyNetworkFeeRate,
        networkFees: context.loc.buyNetworkFees,
        confirmationTime: context.loc.buyConfirmationTime,
        explanation: context.loc.buyNetworkFeeExplanation,
        confirm: context.loc.buyConfirmExpressWithdrawal,
        wait: context.loc.buyWaitForFreeWithdrawal,
      ),
      feeRate: '${FormatAmount.satsApprox(fee.satPerVbyte)} sat/vB',
      networkFee: unit == BitcoinUnit.sats
          ? FormatAmount.sats(fee.sats)
          : FormatAmount.btc(ConvertAmount.satsToBtc(fee.sats)),
      networkFeeFiat:
          '≈ ${FormatAmount.fiat(ConvertAmount.satsToFiat(fee.sats, fee.fiatPerBitcoin), quote.order.payinCurrency, simpleFormat: true)}',
      confirmationTime: context.loc.buyConfirmationTimeValue,
      onBack: () => onEvent(const AccelerateBackPressed()),
      onConfirm: () => onEvent(const AccelerateConfirmPressed()),
      problem: problem,
      busy: busy,
    );
  }
}
