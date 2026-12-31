import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/payin/payin_runner.dart';
import 'package:bull_exchange/src/payin/views/payin_view.dart';
import 'package:bull_exchange/src/widgets/flow_status_view.dart';
import 'package:exchange/steps.dart';
import 'package:flutter/widgets.dart';

/// The page of one payin state, shared by the flows that pay an order in.
class PayinStepView extends StatelessWidget {
  final String? title;
  final PayinState<PayinSpend> payin;

  /// Names the order number a refused payin shows.
  final String orderNumberLabel;
  final PayinExternalLabels externalLabels;
  final void Function(PayinEvent<PayinSpend> event) onEvent;
  final VoidCallback onBack;
  final VoidCallback onLeave;

  const PayinStepView({
    super.key,
    this.title,
    required this.payin,
    required this.orderNumberLabel,
    required this.externalLabels,
    required this.onEvent,
    required this.onBack,
    required this.onLeave,
  });

  @override
  Widget build(BuildContext context) {
    Widget ended(String headline, {String? message}) => FlowStatusView(
      title: title,
      onBack: onBack,
      headline: headline,
      message: message,
      isError: true,
      // The one way out of a payment that failed: outlined, never red.
      actions: [
        FlowAction(
          context.loc.exchangePaymentSentLeave,
          onLeave,
          primary: false,
        ),
      ],
    );
    return switch (payin) {
      PayinRefusedByExchange(:final order, :final txid) => ended(
        context.loc.exchangePayinRefusedByExchange,
        message: [orderNumberLabel, '${order.orderNumber}', ?txid].join(' '),
      ),
      PayinOrderEnded() => ended(context.loc.exchangePayinOrderEnded),
      PayinDepositRefused() => ended(context.loc.exchangePayinDepositRefused),
      PayinBuilding() ||
      PayinBroadcasting() ||
      PayinWriteRefused() ||
      PayinSendFailed() ||
      PayinRechecking() ||
      PayinRecheckFailed() ||
      PayinPayjoinNegotiating() ||
      PayinPayjoinPaused() ||
      PayinVerifying() ||
      PayinUnseen() ||
      PayinUnverified() ||
      PayinWatching() ||
      PayinExternal() ||
      PayinExternalLeaving() ||
      PayinCompleted() ||
      PayinQuoteLapsed() ||
      PayinLeft() ||
      PayinLeftPending() ||
      PayinSessionEnded() => PayinView(
        title: title,
        state: payin,
        onEvent: onEvent,
        onBack: onBack,
        externalLabels: externalLabels,
      ),
    };
  }
}
