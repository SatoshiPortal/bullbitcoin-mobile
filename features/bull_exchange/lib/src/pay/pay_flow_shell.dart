import 'dart:async';

import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/src/payin/review_details.dart';
import 'package:bull_exchange/src/payin/spend_options_section.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/exchange_landing_navigation.dart';
import 'package:bull_exchange/src/pay/presentation/pay_flow.dart';
import 'package:bull_exchange/src/pay/presentation/pay_flow_bloc.dart';
import 'package:bull_exchange/src/pay/pay_amount_view.dart';
import 'package:bull_exchange/src/pay/widgets/sinpe_receipt_card.dart';
import 'package:bull_exchange/src/payin/exchange_payin_ui.dart';
import 'package:bull_exchange/src/payin/done_handoff.dart';
import 'package:bull_exchange/src/payin/order_details_handoff.dart';
import 'package:bull_exchange/src/payin/views/payin_source_view.dart';
import 'package:bull_exchange/src/payin/views/payin_view.dart';
import 'package:bull_exchange/src/payin/views/quote_review_view.dart';
import 'package:bull_exchange/src/payout/payout_requirement_view.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_failure_l10n.dart';
import 'package:bull_exchange/src/recipients/public/recipient_pick_view.dart';
import 'package:bull_exchange/src/session/exchange_session_scope.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/widgets/flow_status_view.dart';
import 'package:bull_exchange/src/widgets/flow_busy.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullActionStack,
        BullAmountHero,
        BullAmountScope,
        BullAmountSign,
        BullDetailsTableItem,
        BullNotice,
        BullNoticeTone,
        BullPageShell,
        BullStackAction;
import 'package:bull_exchange/src/payin/views/exchange_order_result.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

/// The pay flow's one screen: its page stack is a function of the flow
/// state and Back is an event the machine answers.
class PayFlowShell extends StatefulWidget {
  const PayFlowShell({super.key, required this.ui, required this.openOrder});

  final ExchangePayinUi ui;

  /// Opens an order's transaction details, where the payment continues.
  final void Function(BuildContext context, Order order) openOrder;

  @override
  State<PayFlowShell> createState() => _PayFlowShellState();
}

class _PayFlowShellState extends State<PayFlowShell> {
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onShow: () => _visible(true),
    onHide: () => _visible(false),
  );

  late final OrderDetailsHandoff _handoff = OrderDetailsHandoff.of(
    () => context,
  );

  void _visible(bool visible) {
    final bloc = context.read<PayFlowBloc>();
    if (!bloc.isClosed) bloc.add(PayVisibilityChanged(visible: visible));
  }

  /// An app-wallet payin plays in the transaction details from its first
  /// state: the payment status replaces the flow's waiting pages.
  void _follow(PayFlowState state) {
    switch (state) {
      case PayPaying(:final payin, :final request)
          when request.source is PayinFromAppWallet:
        _handoff.paying(payin);
      case PayDone(:final latest, :final txid):
        _handoff.confirmed(latest, payinTxId: txid);
      case _:
        _handoff.fail();
    }
  }

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<PayFlowBloc, PayFlowState>(
      listener: (context, state) => _follow(state),
      child: _flow(context),
    );
  }

  Widget _flow(BuildContext context) {
    return BlocConsumer<PayFlowBloc, PayFlowState>(
      listenWhen: (previous, current) =>
          (current is PayClosed && previous is! PayClosed) ||
          (current is PayDone && previous is! PayDone),
      listener: (context, state) {
        switch (state) {
          case PayDone():
            unawaited(ExchangeSessionScope.refresh(context));
          case PayClosed():
            if (context.canPop()) {
              context.pop();
            } else {
              BullExchangeNavigation.goToDashboard(context);
            }
          case PayLoading() ||
              PayRecipient() ||
              PayRequirements() ||
              PayAmount() ||
              PaySource() ||
              PayOrdering() ||
              PayPaying() ||
              PaySessionEnded():
            break;
        }
      },
      builder: (context, state) {
        final bloc = context.read<PayFlowBloc>();
        final pages = payPagesFor(
          state,
          ui: widget.ui,
          // Details opened on Confirm already follow the payment.
          openOrder: (context, order) {
            if (!_handoff.isOpen) widget.openOrder(context, order);
          },
          onEvent: bloc.add,
          now: clock.now,
          states: bloc.stream,
          current: () => bloc.state,
        );
        return PopScope(
          canPop: state is PayClosed,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) bloc.add(const PayBackPressed());
          },
          child: Navigator(
            pages: pages,
            onDidRemovePage: (page) {
              if (identical(bloc.state, state) && page.key == pages.last.key) {
                bloc.add(const PayBackPressed());
              }
            },
          ),
        );
      },
    );
  }
}

const _recipientKey = ValueKey('pay-recipient');
const _requirementKey = ValueKey('pay-requirement');
const _amountKey = ValueKey('pay-amount');
const _sourceKey = ValueKey('pay-source');
const _orderKey = ValueKey('pay-order');
const _payinKey = ValueKey('pay-payin');
const _endKey = ValueKey('pay-end');

/// The page stack of [state].
List<Page<void>> payPagesFor(
  PayFlowState state, {
  required ExchangePayinUi ui,
  required void Function(BuildContext context, Order order) openOrder,
  required void Function(PayFlowEvent event) onEvent,
  required DateTime Function() now,
  Stream<PayFlowState> states = const Stream.empty(),
  PayFlowState Function()? current,
}) {
  SpendOptionsState spendOf(PayFlowState state) => switch (state) {
    PayOrdering(:final spend) => spend,
    PayLoading() ||
    PayRecipient() ||
    PayRequirements() ||
    PayAmount() ||
    PaySource() ||
    PayPaying() ||
    PayDone() ||
    PaySessionEnded() ||
    PayClosed() => const SpendOptionsNone(),
  };
  Page<void> page(LocalKey key, Widget child) => flowPage(key, child);
  Page<void> status(
    LocalKey key, {
    String Function(BuildContext)? headline,
    String Function(BuildContext)? message,
    bool busy = false,
    bool isError = false,
    List<FlowAction> Function(BuildContext)? actions,
    // Only before a recipient is chosen does the bar name the flow: every
    // later step leaves it with only Back.
    bool titled = false,
  }) => page(
    key,
    Builder(
      builder: (context) => FlowStatusView(
        title: titled ? context.loc.payTitle : null,
        onBack: () => onEvent(const PayBackPressed()),
        headline: headline?.call(context),
        message: message?.call(context),
        busy: busy,
        isError: isError,
        actions: actions?.call(context) ?? const [],
      ),
    ),
  );
  FlowAction back(BuildContext context) => FlowAction(
    context.loc.cancel,
    () => onEvent(const PayBackPressed()),
    primary: false,
  );
  FlowAction retry(BuildContext context) =>
      FlowAction(context.loc.retry, () => onEvent(const PayRetryPressed()));

  /// The one way out of a payment that failed: outlined, never red.
  FlowAction leave(BuildContext context) => FlowAction(
    context.loc.exchangePaymentSentLeave,
    () => onEvent(const PayDonePressed()),
    primary: false,
  );

  List<Page<void>> recipientPages({Recipient? refused}) => [
    page(
      _recipientKey,
      Builder(
        builder: (context) => RecipientPickView(
          filter: payRecipientFilter,
          onPicked: (recipient) => onEvent(PayRecipientPicked(recipient)),
          onBack: () => onEvent(const PayBackPressed()),
          problem: refused == null
              ? null
              : const RecipientsSelectionFailure().toTranslated(context),
        ),
      ),
    ),
  ];
  List<Page<void>> amountPages(
    ReadyRecipient recipient,
    AmountEntryState amount,
  ) => [
    ...recipientPages(),
    switch (amount) {
      final AmountEditing editing => page(
        _amountKey,
        PayAmountView(recipient: recipient, editing: editing, onEvent: onEvent),
      ),
      AmountKycDetour() => status(
        _amountKey,
        headline: (context) => context.loc.sellKycPendingTitle,
        message: (context) => context.loc.sellKycPendingDescription,
        actions: (context) => [
          FlowAction(context.loc.sellCompleteKYC, () {
            unawaited(
              context
                  .push<void>(BullExchangeNavigation.kycPath)
                  .then((_) => onEvent(const PayKycReturned())),
            );
          }),
          back(context),
        ],
      ),
      AmountNoMarket() ||
      AmountFundingDetour() ||
      AmountDone() ||
      AmountSessionRejected() => status(_amountKey, busy: true),
    },
  ];
  List<Page<void>> enteredPages(
    PayOpen open,
    ReadyRecipient recipient,
    EnteredAmount amount,
  ) => amountPages(
    recipient,
    AmountEditing(
      draft: amount.draft,
      quote: RateReady(amount.rate),
      context: open.context.amountContext,
    ),
  );
  List<Page<void>> sourcePages(
    PayOpen open,
    ReadyRecipient recipient,
    EnteredAmount amount,
  ) => [
    ...enteredPages(open, recipient, amount),
    page(
      _sourceKey,
      Builder(
        builder: (context) => PayinSourceView(
          headline: context.loc.exchangePayWith,
          summary: context.loc.exchangePayWithSummary(
            FormatAmount.fiat(
              amount.fiat,
              amount.market.currency.code,
              simpleFormat: true,
            ),
            FormatAmount.sats(amount.sats),
          ),
          amountSats: amount.sats,
          ui: ui,
          onPicked: (source) => onEvent(PaySourcePicked(source)),
          onBack: () => onEvent(const PayBackPressed()),
        ),
      ),
    ),
  ];

  return switch (state) {
    PayLoading(load: ContextFailed(:final problem)) => [
      status(
        _recipientKey,
        message: (context) => problem.toTranslated(context),
        isError: true,
        actions: (context) => [retry(context), back(context)],
        titled: true,
      ),
    ],
    PayLoading() => [status(_recipientKey, busy: true, titled: true)],
    PayRecipient(:final refused) => recipientPages(refused: refused),
    PayRequirements(:final requirements) => [
      ...recipientPages(),
      page(
        _requirementKey,
        Builder(
          builder: (context) => PayoutRequirementView(
            running: requirements,
            onEvent: (event) => onEvent(PayRequirementsChanged(event)),
            onBack: () => onEvent(const PayBackPressed()),
          ),
        ),
      ),
    ],
    PayAmount(:final recipient, :final amount) => amountPages(
      recipient,
      amount,
    ),
    PaySource(:final open, :final recipient, :final amount) => sourcePages(
      open,
      recipient,
      amount,
    ),
    // Creating the order keeps the page that asked for it, then the review.
    PayOrdering(:final open, :final request, :final order, :final spend) =>
      stepPages(
        sourcePages(open, request.recipient, request.amount),
        switch (order) {
          OrderQuoted(:final quoted, :final status) => page(
            _orderKey,
            Builder(
              builder: (context) {
                // The exchange rate folds under "See trade details" instead
                // of riding on the fee row.
                final spendOptions = SpendOptionsSection(
                  spend: spend,
                  changes: states.map(spendOf),
                  current: () => spendOf(current?.call() ?? state),
                  labels: (
                    feePriority: context.loc.payFeePriority,
                    fastest: context.loc.payFastest,
                    networkFees: context.loc.payNetworkFees,
                    advancedSettings: context.loc.payAdvancedSettings,
                    replaceByFee: context.loc.payRbfActivated,
                    selectCoins: context.loc.paySelectCoinsManually,
                    feesUnavailable: context.loc.payErrorFeesUnavailable,
                  ),
                  payjoinOffered: payjoinOffered(quoted.order, request.source),
                  amountSat: payinAmountSat(quoted.order),
                  exchangeRate: payinExchangeRate(quoted.order),
                  fiatCurrency: quoted.order.payoutCurrency,
                  onEvent: (event) => onEvent(PaySpendChanged(event)),
                );
                // No bar title: the amount hero heads the review.
                return QuoteReviewView(
                  rows: const [],
                  orderReference: quoted.order.orderNumber.toString(),
                  // Prototype `ex-pay-review`: what the recipient gets; the
                  // recipient's rows follow.
                  hero: BullAmountHero(
                    amount: exchangeDetailsFiat(
                      context,
                      quoted.order.payoutAmount,
                      quoted.order.payoutCurrency,
                    ),
                    unit: null,
                  ),
                  // Prototype `ex-pay-review`: who is paid and how, the
                  // network fee and payjoin, then what is sent as the last
                  // line; the rest folds under "See trade details".
                  details: [
                    ...payRecipientReviewRows(
                      context,
                      recipient: request.recipient,
                    ),
                    if (spendOptions.hasRows) spendOptions,
                    ?spendOptions.payjoin,
                  ],
                  total: (
                    context.loc.exchangeYouSend,
                    '${exchangeDetailsBitcoin(context, quoted.order.payinAmount, unit: _reviewUnit(context))} ${_reviewUnit(context).code}',
                  ),
                  confirmLabel: context.loc.exchangePayAmount(
                    exchangeDetailsFiat(
                      context,
                      quoted.order.payoutAmount,
                      quoted.order.payoutCurrency,
                    ),
                  ),
                  deadline: quoted.order.confirmationDeadline,
                  refreshLabel: context.loc.exchangePriceHeldFor,
                  links: spendOptions.links,
                  tradeDetails: [
                    if (payinReviewRate(context, quoted.order) case (
                      final label,
                      final value,
                    ))
                      BullDetailsTableItem(
                        label: label,
                        displayValue: value,
                        mutedLabel: true,
                        singleLineLabel: true,
                      ),
                  ],
                  status: status,
                  canConfirm: spendOptionsChosen(spend) is SpendChosen,
                  onConfirm: () => onEvent(PayConfirmPressed(now())),
                  onRetry: () => onEvent(const PayRetryPressed()),
                  onBack: () => onEvent(const PayBackPressed()),
                );
              },
            ),
          ),
          OrderWriteRefused(:final refusal) => status(
            _orderKey,
            message: (context) => refusal.toTranslated(context),
            isError: true,
            actions: (context) => [retry(context), back(context)],
          ),
          OrderCreateFailed(:final problem) => status(
            _orderKey,
            message: (context) => problem.toTranslated(context),
            isError: true,
            actions: (context) => [retry(context), back(context)],
          ),
          OrderUnverified(:final problem) => status(
            _orderKey,
            headline: (context) => context.loc.exchangeStepUnverified,
            message: (context) => problem.toTranslated(context),
            isError: true,
            actions: (context) => [
              FlowAction(
                context.loc.exchangeStepCheckAgain,
                () => onEvent(const PayRetryPressed()),
              ),
              back(context),
            ],
          ),
          OrderVerifying() => status(
            _orderKey,
            message: (context) => context.loc.exchangeStepVerifying,
            busy: true,
          ),
          OrderCreating() ||
          OrderPlaced() ||
          OrderCommitted() ||
          OrderSessionEnded() ||
          OrderAmountRefused() ||
          OrderLeft() => null,
        },
      ),
    PayPaying(:final payin, :final request) => [
      switch (payin) {
        PayinRefusedByExchange(:final order, :final txid) => status(
          _payinKey,
          headline: (context) => context.loc.exchangePayinRefusedByExchange,
          message: (context) => [
            context.loc.payOrderNumber,
            '${order.orderNumber}',
            ?txid,
          ].join(' '),
          isError: true,
          actions: (context) => [leave(context)],
        ),
        PayinOrderEnded() => status(
          _payinKey,
          headline: (context) => context.loc.exchangePayinOrderEnded,
          isError: true,
          actions: (context) => [leave(context)],
        ),
        PayinDepositRefused() => status(
          _payinKey,
          headline: (context) => context.loc.exchangePayinDepositRefused,
          isError: true,
          actions: (context) => [leave(context)],
        ),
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
        PayinSessionEnded() => page(
          _payinKey,
          Builder(
            builder: (context) => PayinView(
              state: payin,
              onEvent: (event) => onEvent(PayPayinChanged(event)),
              onBack: () => onEvent(const PayBackPressed()),
              externalLabels: (
                refreshIn: context.loc.exchangePriceHeldFor,
                copyInvoice: context.loc.payCopyInvoice,
                depositAddress: context.loc.payDepositAddress,
                // Who the fiat goes to, when the recipient has a name.
                payoutFor: (fiat) => switch (request
                    .recipient
                    .chosen
                    .recipient
                    .onRail
                    .displayName) {
                  final name? when name.trim().isNotEmpty =>
                    context.loc.exchangePayinExternalForRecipient(fiat, name),
                  _ => context.loc.exchangeReviewFor(fiat),
                },
                qrTitle: context.loc.payQrCode,
              ),
            ),
          ),
        ),
      },
    ],
    PayDone(receipt: null, :final order) => [
      page(
        _endKey,
        Builder(
          builder: (context) => ExchangeDoneHandoff(
            order: order,
            openOrder: openOrder,
            child: ExchangeOrderResult(
              order: order,
              title: context.loc.detailsBillPayment,
              status: context.loc.exchangePayinReceived,
              amount: exchangeDetailsFiat(
                context,
                order.payoutAmount,
                order.payoutCurrency,
              ),
              sign: BullAmountSign.debit,
              onClose: () => onEvent(const PayDonePressed()),
              message: payinDoneMessage(
                context,
                order,
                balanceNote:
                    order is FiatPaymentOrder &&
                        order.recipientToDisplay != null
                    ? (order.isPayinCompleted
                          ? context
                                .loc
                                .payPaymentPayinConfirmedDescriptionDetails
                          : context.loc.payPaymentInProgressDescriptionDetails)(
                        order.payoutAmountToDisplay,
                        order.recipientToDisplay ?? '',
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    ],
    final PayDone done => [
      page(
        _endKey,
        Builder(
          builder: (context) => ExchangeDoneHandoff(
            order: done.order,
            openOrder: openOrder,
            child: _ReceiptView(done: done, onEvent: onEvent),
          ),
        ),
      ),
    ],
    PaySessionEnded() => [
      status(
        _endKey,
        message: (context) => context.loc.exchangeFlowSessionEnded,
        actions: (context) => [
          FlowAction(
            context.loc.closeDialogButton,
            () => onEvent(const PayDonePressed()),
          ),
        ],
      ),
    ],
    PayClosed() => [status(_endKey)],
  };
}

BitcoinUnit _reviewUnit(BuildContext context) =>
    BullAmountScope.maybeOf(context)?.snapshot.unit ?? BitcoinUnit.sats;

/// A SINPE payment's receipt, updated by the bounded receipt watch; a watch
/// that timed out or could not read offers Check again.
class _ReceiptView extends StatelessWidget {
  const _ReceiptView({required this.done, required this.onEvent});

  final PayDone done;
  final void Function(PayFlowEvent event) onEvent;

  @override
  Widget build(BuildContext context) {
    final latest = done.latest;
    final stalled = switch (done.receipt) {
      WatchUnreadable() || WatchTimedOut() => true,
      null ||
      WatchWatching() ||
      WatchPaused() ||
      WatchDone() ||
      WatchReceipt() ||
      WatchFailed() ||
      WatchSessionEnded() ||
      WatchLeft() => false,
    };
    final loc = context.loc;
    final doneAction = BullStackAction(
      label: loc.payDone,
      onPressed: () => onEvent(const PayDonePressed()),
    );
    return BullPageShell(
      title: loc.paySinpeReceipt,
      onAction: doneAction.onPressed,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (latest is FiatPaymentOrder)
            SinpeReceiptCard(
              order: latest,
              sent: latest.payoutStatus == OrderPayoutStatus.completed,
            ),
          if (stalled)
            BullNotice(
              body: loc.exchangeStepUnverified,
              tone: BullNoticeTone.error,
            ),
        ],
      ),
      footer: BullActionStack(
        primary: stalled
            ? BullStackAction(
                label: loc.exchangeStepCheckAgain,
                onPressed: () => onEvent(const PayRetryPressed()),
              )
            : doneAction,
        secondary: [if (stalled) doneAction],
      ),
    );
  }
}
