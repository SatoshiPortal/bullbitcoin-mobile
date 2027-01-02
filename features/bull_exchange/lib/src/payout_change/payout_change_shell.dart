import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/exchange_landing_navigation.dart';
import 'package:bull_exchange/src/payout_change/payout_change_view.dart';
import 'package:bull_exchange/src/payout_change/presentation/payout_change_bloc.dart';
import 'package:bull_exchange/src/payout_change/presentation/payout_change_flow.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/widgets/flow_status_view.dart';
import 'package:exchange/steps.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The flow's one screen: its page is a function of the flow state, and Back
/// is an event it answers.
class PayoutChangeShell extends StatelessWidget {
  final Stream<BitcoinUnit> unit;

  const PayoutChangeShell({super.key, required this.unit});

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: unit,
    initialData: BitcoinUnit.btc,
    builder: (context, unit) =>
        BlocConsumer<PayoutChangeBloc, PayoutChangeState>(
          listener: (context, state) {
            if (state is! PayoutChangeClosed) return;
            if (context.canPop()) {
              context.pop(state.changed);
            } else {
              BullExchangeNavigation.goToDashboard(context);
            }
          },
          builder: (context, state) {
            final bloc = context.read<PayoutChangeBloc>();
            return PopScope(
              canPop: state is PayoutChangeClosed,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) bloc.add(const PayoutChangeBackPressed());
              },
              child: payoutChangeViewFor(
                context,
                state,
                unit: unit.data ?? BitcoinUnit.btc,
                onEvent: bloc.add,
              ),
            );
          },
        ),
  );
}

/// The page of [state].
Widget payoutChangeViewFor(
  BuildContext context,
  PayoutChangeState state, {
  required BitcoinUnit unit,
  required void Function(PayoutChangeEvent event) onEvent,
}) {
  final loc = context.loc;
  void onBack() => onEvent(const PayoutChangeBackPressed());
  void onRetry() => onEvent(const PayoutChangeRetryPressed());
  FlowStatusView status({
    String? headline,
    String? message,
    bool busy = false,
    List<FlowAction> actions = const [],
  }) => FlowStatusView(
    title: loc.payoutChangeTitle,
    onBack: onBack,
    headline: headline,
    message: message,
    busy: busy,
    isError: !busy,
    actions: actions,
  );
  PayoutChangeView form(
    PayoutChangeContext order,
    PayoutChangeDraft draft, {
    bool busy = false,
    String? problem,
  }) => PayoutChangeView(
    order: order,
    draft: draft,
    unit: unit,
    busy: busy,
    problem: problem,
    onEvent: onEvent,
  );
  return switch (state) {
    PayoutChangeLoading(load: ContextFailed(:final problem)) => status(
      message: problem.toTranslated(context),
      actions: [
        FlowAction(loc.retry, onRetry),
        FlowAction(loc.cancel, onBack, primary: false),
      ],
    ),
    PayoutChangeLoading() || PayoutChangeClosed() => status(busy: true),
    PayoutChangeUnavailable() => status(
      message: loc.payoutChangeUnavailable,
      actions: [FlowAction(loc.closeDialogButton, onBack)],
    ),
    PayoutChangeSessionEnded() => status(
      message: loc.exchangeFlowSessionEnded,
      actions: [FlowAction(loc.closeDialogButton, onBack)],
    ),
    PayoutChangeEditing(
      :final context,
      :final draft,
      :final resolving,
      :final addressUnavailable,
    ) =>
      form(
        context,
        draft,
        busy: resolving,
        problem: addressUnavailable ? loc.buyPayoutAddressUnavailable : null,
      ),
    PayoutChangeSending(context: final order, :final draft, :final confirm) =>
      switch (confirm) {
        ConfirmWriteRefused(:final refusal) => form(
          order,
          draft,
          problem: refusal.toTranslated(context),
        ),
        ConfirmFailed(:final problem) => form(
          order,
          draft,
          problem: problem.toTranslated(context),
        ),
        ConfirmUnverified(:final problem) => status(
          headline: loc.exchangeStepUnverified,
          message: problem.toTranslated(context),
          actions: [
            FlowAction(loc.exchangeStepCheckAgain, onRetry),
            FlowAction(loc.exchangePaymentSentLeave, onBack, primary: false),
          ],
        ),
        ConfirmVerifying() => status(
          message: loc.exchangeStepVerifying,
          busy: true,
        ),
        ConfirmConfirming() ||
        ConfirmConfirmed() ||
        ConfirmSessionEnded() ||
        ConfirmLeft() => form(order, draft, busy: true),
      },
  };
}
