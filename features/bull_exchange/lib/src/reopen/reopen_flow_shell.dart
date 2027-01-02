import 'dart:async';

import 'package:bull_exchange/src/buy/buy_payout_method_label.dart';
import 'package:bull_exchange/src/buy/views/buy_review_view.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/exchange_landing_navigation.dart';
import 'package:bull_exchange/src/pay/pay_review_view.dart';
import 'package:bull_exchange/src/payin/exchange_payin_ui.dart';
import 'package:bull_exchange/src/payin/order_details_handoff.dart';
import 'package:bull_exchange/src/payin/review_details.dart';
import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/src/payin/views/payin_source_view.dart';
import 'package:bull_exchange/src/payin/views/payin_step_view.dart';
import 'package:bull_exchange/src/reopen/presentation/reopen_flow.dart';
import 'package:bull_exchange/src/reopen/presentation/reopen_flow_bloc.dart';
import 'package:bull_exchange/src/reopen/presentation/reopen_order.dart';
import 'package:bull_exchange/src/sell/views/sell_review_view.dart';
import 'package:bull_exchange/src/session/exchange_session_scope.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/widgets/flow_busy.dart';
import 'package:bull_exchange/src/widgets/flow_status_view.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;
import 'package:transactions/routes.dart';

/// The reopen flow's one screen, over the pages of the buy, sell and pay
/// flows: its page stack is a function of the flow state.
class ReopenFlowShell extends StatefulWidget {
  final ExchangePayinUi ui;
  final Stream<BitcoinUnit> unit;

  const ReopenFlowShell({super.key, required this.ui, required this.unit});

  @override
  State<ReopenFlowShell> createState() => _ReopenFlowShellState();
}

class _ReopenFlowShellState extends State<ReopenFlowShell> {
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onShow: () => _visible(true),
    onHide: () => _visible(false),
  );
  late final OrderDetailsHandoff _handoff = OrderDetailsHandoff(_openDetails);
  late final StreamSubscription<BitcoinUnit> _units;
  BitcoinUnit _unit = BitcoinUnit.btc;

  /// Back from the details of an order that went through leaves the flow.
  Future<void> _openDetails(PendingOrder pending) async {
    await TransactionsNavigation.openPendingOrder(context, pending);
    if (!mounted) return;
    final bloc = context.read<ReopenFlowBloc>();
    if (bloc.state is ReopenPaid || bloc.state is ReopenBought) {
      bloc.add(const ReopenBackPressed());
    }
  }

  void _visible(bool visible) {
    final bloc = context.read<ReopenFlowBloc>();
    if (!bloc.isClosed) bloc.add(ReopenVisibilityChanged(visible: visible));
  }

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _units = widget.unit.listen((unit) {
      if (mounted) setState(() => _unit = unit);
    });
  }

  @override
  void dispose() {
    unawaited(_units.cancel());
    _lifecycle.dispose();
    super.dispose();
  }

  void _follow(ReopenFlowState state) {
    switch (state) {
      case ReopenConfirming(
        :final order,
        confirm: ConfirmConfirming() || ConfirmVerifying(),
      ):
        _handoff.working(order);
      case ReopenPaying(:final payin, source: PayinFromAppWallet()):
        _handoff.paying(payin);
      case ReopenBought(:final order):
        _handoff.confirmed(order);
      case ReopenPaid(:final order, :final txid):
        // Paid from another wallet: the details under this flow show it.
        if (!_handoff.isOpen) {
          context.read<ReopenFlowBloc>().add(const ReopenBackPressed());
        }
        _handoff.confirmed(order, payinTxId: txid);
      case ReopenLoading() ||
          ReopenSourcePick() ||
          ReopenReview() ||
          ReopenConfirming() ||
          ReopenPaying() ||
          ReopenSessionEnded() ||
          ReopenClosed():
        _handoff.fail();
    }
  }

  @override
  Widget build(BuildContext context) =>
      BlocListener<ReopenFlowBloc, ReopenFlowState>(
        listener: (context, state) => _follow(state),
        child: _flow(context),
      );

  Widget _flow(BuildContext context) =>
      BlocConsumer<ReopenFlowBloc, ReopenFlowState>(
        listenWhen: (previous, current) =>
            (current is ReopenClosed && previous is! ReopenClosed) ||
            (current is ReopenPaid && previous is! ReopenPaid) ||
            (current is ReopenBought && previous is! ReopenBought),
        listener: (context, state) {
          switch (state) {
            case ReopenBought() || ReopenPaid():
              unawaited(ExchangeSessionScope.refresh(context));
            case ReopenClosed():
              if (context.canPop()) {
                context.pop();
              } else {
                BullExchangeNavigation.goToDashboard(context);
              }
            case ReopenLoading() ||
                ReopenSourcePick() ||
                ReopenReview() ||
                ReopenConfirming() ||
                ReopenPaying() ||
                ReopenSessionEnded():
              break;
          }
        },
        builder: (context, state) {
          final bloc = context.read<ReopenFlowBloc>();
          final pages = reopenPagesFor(
            state,
            ui: widget.ui,
            unit: _unit,
            onEvent: bloc.add,
            now: clock.now,
            states: bloc.stream,
            current: () => bloc.state,
          );
          return PopScope(
            canPop: state is ReopenClosed,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) bloc.add(const ReopenBackPressed());
            },
            child: Navigator(
              pages: pages,
              onDidRemovePage: (page) {
                if (identical(bloc.state, state) &&
                    page.key == pages.last.key) {
                  bloc.add(const ReopenBackPressed());
                }
              },
            ),
          );
        },
      );
}

const _sourceKey = ValueKey('reopen-source');
const _reviewKey = ValueKey('reopen-review');
const _payinKey = ValueKey('reopen-payin');
const _statusKey = ValueKey('reopen-status');

/// The page stack of [state].
List<Page<void>> reopenPagesFor(
  ReopenFlowState state, {
  required ExchangePayinUi ui,
  required BitcoinUnit unit,
  required void Function(ReopenFlowEvent event) onEvent,
  required DateTime Function() now,
  Stream<ReopenFlowState> states = const Stream.empty(),
  ReopenFlowState Function()? current,
}) {
  void back() => onEvent(const ReopenBackPressed());
  void retry() => onEvent(const ReopenRetryPressed());

  Page<void> status(
    String Function(BuildContext) title, {
    String Function(BuildContext)? headline,
    String Function(BuildContext)? message,
    bool busy = false,
    bool isError = false,
    List<FlowAction> Function(BuildContext)? actions,
  }) => flowPage(
    _statusKey,
    Builder(
      builder: (context) => FlowStatusView(
        title: title(context),
        onBack: back,
        headline: headline?.call(context),
        message: message?.call(context),
        busy: busy,
        isError: isError,
        actions: actions?.call(context) ?? const [],
      ),
    ),
  );

  String orderTitle(BuildContext context) => context.loc.sellOrderNumber;

  Page<void> source(Order order) => flowPage(
    _sourceKey,
    Builder(
      builder: (context) => PayinSourceView(
        title: _payinTitle(context, order),
        headline: context.loc.exchangePayWith,
        summary: context.loc.exchangePayWithSummary(
          FormatAmount.fiat(
            order.payoutAmount,
            order.payoutCurrency,
            simpleFormat: true,
          ),
          FormatAmount.sats(payinAmountSat(order)),
        ),
        amountSats: payinAmountSat(order),
        rail: payinNetworkOf(order),
        ui: ui,
        onPicked: (source) => onEvent(ReopenSourcePicked(source)),
        onBack: back,
      ),
    ),
  );

  List<Page<void>> over(Order order, PayinSource source_, Page<void> page) => [
    if (source_.rail != BtcNetwork.lightning) source(order),
    page,
  ];

  return switch (state) {
    ReopenLoading(:final problem?) => [
      status(
        orderTitle,
        message: (context) => problem.toTranslated(context),
        isError: true,
        actions: (context) => [
          FlowAction(context.loc.retry, retry),
          FlowAction(context.loc.cancel, back, primary: false),
        ],
      ),
    ],
    ReopenSourcePick(:final order) => [source(order)],
    ReopenReview(source: null) => [
      _buyReview(state, unit: unit, now: now, onEvent: onEvent),
    ],
    ReopenReview(:final order, source: final paidFrom?) => over(
      order,
      paidFrom,
      _payinReview(
        state,
        paidFrom,
        unit: unit,
        now: now,
        onEvent: onEvent,
        states: states,
        current: current ?? () => state,
      ),
    ),
    ReopenConfirming(confirm: ConfirmUnverified(:final problem)) => [
      status(
        (context) => context.loc.buyInputTitle,
        headline: (context) => context.loc.exchangeStepUnverified,
        message: (context) => problem.toTranslated(context),
        isError: true,
        actions: (context) => [
          FlowAction(context.loc.exchangeStepCheckAgain, retry),
          FlowAction(
            context.loc.exchangePaymentSentLeave,
            back,
            primary: false,
          ),
        ],
      ),
    ],
    ReopenConfirming(:final confirm) => [
      status(
        (context) => context.loc.buyInputTitle,
        message: (context) => confirm is ConfirmVerifying
            ? context.loc.exchangeStepVerifying
            : context.loc.buyConfirmAwaitingConfirmation,
        busy: true,
      ),
    ],
    ReopenPaying(:final order, :final payin) => [
      flowPage(
        _payinKey,
        Builder(
          builder: (context) {
            final loc = context.loc;
            final sell = order is SellOrder;
            return PayinStepView(
              title: sell ? loc.sellTitle : loc.payTitle,
              payin: payin,
              orderNumberLabel: sell ? loc.sellOrderNumber : loc.payOrderNumber,
              externalLabels: (
                refreshIn: loc.exchangePriceHeldFor,
                copyInvoice: sell ? loc.sellCopyInvoice : loc.payCopyInvoice,
                depositAddress: sell
                    ? loc.sellDepositAddress
                    : loc.payDepositAddress,
                payoutFor: (fiat) => switch (order) {
                  final FiatPaymentOrder order => payoutForRecipient(
                    context,
                    fiat,
                    orderRecipientName(order),
                  ),
                  _ => loc.exchangeReviewFor(fiat),
                },
                qrTitle: sell ? loc.sellQrCode : loc.payQrCode,
              ),
              onEvent: (event) => onEvent(ReopenPayinChanged(event)),
              onBack: back,
              onLeave: back,
            );
          },
        ),
      ),
    ],
    ReopenSessionEnded() => [
      status(
        orderTitle,
        message: (context) => context.loc.exchangeFlowSessionEnded,
        actions: (context) => [FlowAction(context.loc.closeDialogButton, back)],
      ),
    ],
    ReopenLoading() ||
    ReopenBought() ||
    ReopenPaid() ||
    ReopenClosed() => [status(orderTitle, busy: true)],
  };
}

String _payinTitle(BuildContext context, Order order) =>
    order is SellOrder ? context.loc.exchangeSellTitle : context.loc.payTitle;

/// The confirm page of the buy flow.
Page<void> _buyReview(
  ReopenReview state, {
  required BitcoinUnit unit,
  required DateTime Function() now,
  required void Function(ReopenFlowEvent event) onEvent,
}) => flowPage(
  _reviewKey,
  Builder(
    builder: (context) {
      final order = state.order;
      if (order is! BuyOrder) return const SizedBox.shrink();
      final liquid = order.liquidAddress;
      final bitcoin = order.bitcoinAddress;
      final lightning = order.lightningAddress ?? order.lightningInvoice;
      return BuyReviewView(
        order: order,
        status: state.quote.status,
        notice: state.notice,
        unit: unit,
        // The order keeps its address, not the wallet it belongs to.
        sendTo: buyPayoutMethodLabel(context, switch (order.payoutMethod) {
          OrderPaymentMethod.liquid => BtcNetwork.liquid,
          OrderPaymentMethod.lnAddress ||
          OrderPaymentMethod.lnInvoice ||
          OrderPaymentMethod.lnUrl => BtcNetwork.lightning,
          _ => BtcNetwork.bitcoin,
        }),
        address: switch (order.payoutMethod) {
          OrderPaymentMethod.liquid when liquid != null => (
            rail: BtcNetwork.liquid,
            address: liquid,
          ),
          OrderPaymentMethod.bitcoin when bitcoin != null => (
            rail: BtcNetwork.bitcoin,
            address: bitcoin,
          ),
          OrderPaymentMethod.lnAddress || OrderPaymentMethod.lnInvoice
              when lightning != null =>
            (rail: BtcNetwork.lightning, address: lightning),
          _ => null,
        },
        onConfirm: () => onEvent(ReopenConfirmPressed(now())),
        onRetry: () => onEvent(const ReopenRetryPressed()),
        onBack: () => onEvent(const ReopenBackPressed()),
      );
    },
  ),
);

/// The confirm page of the sell or pay flow.
Page<void> _payinReview(
  ReopenReview state,
  PayinSource source, {
  required BitcoinUnit unit,
  required DateTime Function() now,
  required void Function(ReopenFlowEvent event) onEvent,
  required Stream<ReopenFlowState> states,
  required ReopenFlowState Function() current,
}) {
  SpendOptionsState spendOf(ReopenFlowState state) =>
      state is ReopenReview ? state.spend : const SpendOptionsNone();
  return flowPage(
    _reviewKey,
    Builder(
      builder: (context) {
        final order = state.order;
        void onSpend(SpendOptionsEvent event) =>
            onEvent(ReopenSpendChanged(event));
        void onConfirm() => onEvent(ReopenConfirmPressed(now()));
        void onRetry() => onEvent(const ReopenRetryPressed());
        void onBack() => onEvent(const ReopenBackPressed());
        if (order is FiatPaymentOrder) {
          return PayReviewView(
            order: order,
            status: state.quote.status,
            source: source,
            payoutRows: orderRecipientRows(
              context,
              order: order,
              methodLabel: context.loc.payPaymentMethod,
              nameLabel: context.loc.payRecipientName,
            ),
            spend: state.spend,
            spendChanges: states.map(spendOf),
            currentSpend: () => spendOf(current()),
            onSpend: onSpend,
            onConfirm: onConfirm,
            onRetry: onRetry,
            onBack: onBack,
          );
        }
        final currency = FiatCurrency.values
            .where((currency) => currency.code == order.payoutCurrency)
            .firstOrNull;
        return SellReviewView(
          order: order,
          status: state.quote.status,
          source: source,
          payoutRows: [
            if (order.isBalancePayout && currency != null)
              balanceReviewRow(context, currency),
          ],
          unit: unit,
          spend: state.spend,
          spendChanges: states.map(spendOf),
          currentSpend: () => spendOf(current()),
          onSpend: onSpend,
          onConfirm: onConfirm,
          onRetry: onRetry,
          onBack: onBack,
        );
      },
    ),
  );
}
