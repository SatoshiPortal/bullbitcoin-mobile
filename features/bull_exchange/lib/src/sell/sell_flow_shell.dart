import 'dart:async';

import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/src/payin/review_details.dart';
import 'package:bull_exchange/src/payin/spend_options_section.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/exchange_landing_navigation.dart';
import 'package:bull_exchange/src/payin/exchange_payin_ui.dart';
import 'package:bull_exchange/src/payin/done_handoff.dart';
import 'package:bull_exchange/src/payin/order_details_handoff.dart';
import 'package:bull_exchange/src/payin/views/payin_view.dart';
import 'package:bull_exchange/src/payin/views/quote_review_view.dart';
import 'package:bull_exchange/src/payout/payout_requirement_view.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_failure_l10n.dart';
import 'package:bull_exchange/src/recipients/public/recipient_pick_view.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow_bloc.dart';
import 'package:bull_exchange/src/sell/views/sell_amount_view.dart';
import 'package:bull_exchange/src/sell/views/sell_payout_view.dart';
import 'package:bull_exchange/src/session/exchange_session_scope.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/widgets/flow_status_view.dart';
import 'package:bull_exchange/src/widgets/flow_busy.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountHero, BullAmountSign, BullDetailsTableItem;
import 'package:bull_exchange/src/payin/views/exchange_order_result.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

/// The sell flow's one screen: its page stack is a function of the flow
/// state and Back is an event the machine answers.
class SellFlowShell extends StatefulWidget {
  const SellFlowShell({
    super.key,
    required this.ui,
    required this.openOrder,
    required this.unit,
  });

  final ExchangePayinUi ui;

  /// The user's bitcoin unit, for the amount field.
  final Stream<BitcoinUnit> unit;

  /// Opens an order's transaction details, where the payment continues.
  final void Function(BuildContext context, Order order) openOrder;

  @override
  State<SellFlowShell> createState() => _SellFlowShellState();
}

class _SellFlowShellState extends State<SellFlowShell> {
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onShow: () => _visible(true),
    onHide: () => _visible(false),
  );

  late final OrderDetailsHandoff _handoff = OrderDetailsHandoff.of(
    () => context,
  );

  late final StreamSubscription<BitcoinUnit> _units;
  BitcoinUnit _unit = BitcoinUnit.btc;

  void _visible(bool visible) {
    final bloc = context.read<SellFlowBloc>();
    if (!bloc.isClosed) bloc.add(SellVisibilityChanged(visible: visible));
  }

  /// An app-wallet payin plays in the transaction details from its first
  /// state: the payment status replaces the flow's waiting pages.
  void _follow(SellFlowState state) {
    switch (state) {
      case SellPaying(:final payin, :final request)
          when request.source is PayinFromAppWallet:
        _handoff.paying(payin);
      case SellDone(:final order, :final txid):
        _handoff.confirmed(order, payinTxId: txid);
      case _:
        _handoff.fail();
    }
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

  @override
  Widget build(BuildContext context) {
    return BlocListener<SellFlowBloc, SellFlowState>(
      listener: (context, state) => _follow(state),
      child: _flow(context),
    );
  }

  Widget _flow(BuildContext context) {
    return BlocConsumer<SellFlowBloc, SellFlowState>(
      listenWhen: (previous, current) =>
          (current is SellClosed && previous is! SellClosed) ||
          (current is SellDone && previous is! SellDone),
      listener: (context, state) {
        switch (state) {
          case SellDone():
            unawaited(ExchangeSessionScope.refresh(context));
          case SellClosed():
            if (context.canPop()) {
              context.pop();
            } else {
              BullExchangeNavigation.goToDashboard(context);
            }
          case SellLoading() ||
              SellAmount() ||
              SellPayoutPick() ||
              SellRecipient() ||
              SellRequirements() ||
              SellOrdering() ||
              SellPaying() ||
              SellSessionEnded():
            break;
        }
      },
      builder: (context, state) {
        final bloc = context.read<SellFlowBloc>();
        final pages = sellPagesFor(
          state,
          ui: widget.ui,
          unit: _unit,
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
          canPop: state is SellClosed,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) bloc.add(const SellBackPressed());
          },
          child: Navigator(
            pages: pages,
            onDidRemovePage: (page) {
              if (identical(bloc.state, state) && page.key == pages.last.key) {
                bloc.add(const SellBackPressed());
              }
            },
          ),
        );
      },
    );
  }
}

const _amountKey = ValueKey('sell-amount');
const _payoutKey = ValueKey('sell-payout');
const _recipientKey = ValueKey('sell-recipient');
const _requirementKey = ValueKey('sell-requirement');
const _orderKey = ValueKey('sell-order');
const _payinKey = ValueKey('sell-payin');
const _endKey = ValueKey('sell-end');

/// The page stack of [state].
List<Page<void>> sellPagesFor(
  SellFlowState state, {
  required ExchangePayinUi ui,
  BitcoinUnit unit = BitcoinUnit.btc,
  required void Function(BuildContext context, Order order) openOrder,
  required void Function(SellFlowEvent event) onEvent,
  required DateTime Function() now,
  Stream<SellFlowState> states = const Stream.empty(),
  SellFlowState Function()? current,
}) {
  SpendOptionsState spendOf(SellFlowState state) => switch (state) {
    SellOrdering(:final spend) => spend,
    SellLoading() ||
    SellAmount() ||
    SellPayoutPick() ||
    SellRecipient() ||
    SellRequirements() ||
    SellPaying() ||
    SellDone() ||
    SellSessionEnded() ||
    SellClosed() => const SpendOptionsNone(),
  };
  Page<void> page(LocalKey key, Widget child) => flowPage(key, child);
  Page<void> status(
    LocalKey key, {
    String Function(BuildContext)? headline,
    String Function(BuildContext)? message,
    bool busy = false,
    bool isError = false,
    List<FlowAction> Function(BuildContext)? actions,
  }) => page(
    key,
    Builder(
      builder: (context) => FlowStatusView(
        title: context.loc.sellTitle,
        onBack: () => onEvent(const SellBackPressed()),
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
    () => onEvent(const SellBackPressed()),
    primary: false,
  );
  FlowAction retry(BuildContext context) =>
      FlowAction(context.loc.retry, () => onEvent(const SellRetryPressed()));
  FlowAction leave(BuildContext context) => FlowAction(
    context.loc.exchangePaymentSentLeave,
    () => onEvent(const SellDonePressed()),
  );

  List<Page<void>> amountPages(
    SellOpen open,
    AmountEntryState amount,
    PayinSource? source, {
    bool maxUnavailable = false,
  }) => switch (amount) {
    final AmountEditing editing => [
      page(
        _amountKey,
        SellAmountView(
          open: open,
          editing: editing,
          source: source,
          maxUnavailable: maxUnavailable,
          unit: unit,
          onEvent: onEvent,
        ),
      ),
    ],
    AmountKycDetour() => [
      status(
        _amountKey,
        headline: (context) => context.loc.sellKycPendingTitle,
        message: (context) => context.loc.sellKycPendingDescription,
        actions: (context) => [
          FlowAction(context.loc.sellCompleteKYC, () {
            unawaited(
              context
                  .push<void>(BullExchangeNavigation.kycPath)
                  .then((_) => onEvent(const SellKycReturned())),
            );
          }),
          back(context),
        ],
      ),
    ],
    AmountNoMarket() ||
    AmountFundingDetour() ||
    AmountDone() ||
    AmountSessionRejected() => [status(_amountKey, busy: true)],
  };
  List<Page<void>> enteredPages(
    SellOpen open,
    EnteredAmount amount,
    PayinSource source,
  ) => amountPages(
    open,
    AmountEditing(
      draft: amount.draft,
      quote: RateReady(amount.rate),
      context: open.context.amountContext,
    ),
    source,
  );
  List<Page<void>> payoutPages(
    SellOpen open,
    EnteredAmount amount,
    PayinSource source,
  ) => [
    ...enteredPages(open, amount, source),
    page(_payoutKey, SellPayoutView(onEvent: onEvent)),
  ];
  List<Page<void>> recipientPages(
    SellOpen open,
    EnteredAmount amount,
    PayinSource source, {
    Recipient? refused,
  }) => [
    ...payoutPages(open, amount, source),
    page(
      _recipientKey,
      Builder(
        builder: (context) => RecipientPickView(
          filter: sellRecipientFilter(amount.market),
          onPicked: (recipient) => onEvent(SellRecipientPicked(recipient)),
          onBack: () => onEvent(const SellBackPressed()),
          problem: refused == null
              ? null
              : const RecipientsSelectionFailure().toTranslated(context),
        ),
      ),
    ),
  ];
  List<Page<void>> orderBase(SellOpen open, SellRequest request) =>
      switch (request.payout) {
        SellToBalance() => payoutPages(open, request.amount, request.source),
        SellToRecipient() => recipientPages(
          open,
          request.amount,
          request.source,
        ),
      };

  return switch (state) {
    SellLoading(load: ContextFailed(:final problem)) => [
      status(
        _amountKey,
        message: (context) => problem.toTranslated(context),
        isError: true,
        actions: (context) => [retry(context), back(context)],
      ),
    ],
    SellLoading() => [status(_amountKey, busy: true)],
    SellAmount(
      :final open,
      :final amount,
      :final source,
      :final maxUnavailable,
    ) =>
      amountPages(open, amount, source, maxUnavailable: maxUnavailable),
    SellPayoutPick(:final open, :final amount, :final source) => payoutPages(
      open,
      amount,
      source,
    ),
    SellRecipient(:final open, :final amount, :final source, :final refused) =>
      recipientPages(open, amount, source, refused: refused),
    SellRequirements(
      :final open,
      :final amount,
      :final source,
      :final requirements,
    ) =>
      [
        ...recipientPages(open, amount, source),
        page(
          _requirementKey,
          Builder(
            builder: (context) => PayoutRequirementView(
              title: context.loc.sellTitle,
              running: requirements,
              onEvent: (event) => onEvent(SellRequirementsChanged(event)),
              onBack: () => onEvent(const SellBackPressed()),
            ),
          ),
        ),
      ],
    // Creating the order keeps the page that asked for it, then the review.
    SellOrdering(:final open, :final request, :final order, :final spend) =>
      stepPages(orderBase(open, request), switch (order) {
        OrderQuoted(:final quoted, :final status) => page(
          _orderKey,
          Builder(
            builder: (context) => QuoteReviewView(
              title: context.loc.sellTitle,
              rows: sellReviewRows(
                context,
                quoted.order,
                showPayin: false,
                showPayout: false,
              ),
              orderReference: quoted.order.orderNumber.toString(),
              hero: BullAmountHero(
                amount: exchangeDetailsBitcoin(
                  context,
                  quoted.order.payinAmount,
                  unit: unit,
                ),
                unit: unit.code.toUpperCase(),
                fiat: exchangeDetailsFiat(
                  context,
                  quoted.order.payoutAmount,
                  quoted.order.payoutCurrency,
                ),
                status: context.loc.detailsRequestedAmount,
                sign: BullAmountSign.debit,
              ),
              deadline: quoted.order.confirmationDeadline,
              refreshLabel: context.loc.sellPriceWillRefreshIn,
              details: [
                ?payinDepositRow(
                  context,
                  label: context.loc.sellDepositAddress,
                  order: quoted.order,
                  source: request.source,
                ),
                ...switch (request.payout) {
                  SellToBalance() => [
                    BullDetailsTableItem(
                      label: context.loc.sellPayoutRecipient,
                      displayValue: _balanceName(
                        context,
                        request.amount.market.currency,
                      ),
                    ),
                  ],
                  SellToRecipient(:final recipient) => recipientReviewRows(
                    context,
                    recipient: recipient,
                    methodLabel: context.loc.recipientsPayoutMethod,
                    nameLabel: context.loc.sellPayoutRecipient,
                  ),
                },
                ?payinWalletRow(
                  context,
                  label: context.loc.sellPayFromWallet,
                  source: request.source,
                  secureBitcoinWallet: context.loc.sellSecureBitcoinWallet,
                  instantPayments: context.loc.sellInstantPayments,
                ),
                SpendOptionsSection(
                  spend: spend,
                  changes: states.map(spendOf),
                  current: () => spendOf(current?.call() ?? state),
                  labels: (
                    feePriority: context.loc.sellFeePriority,
                    fastest: context.loc.sellFastest,
                    networkFees: context.loc.sellSendPaymentNetworkFees,
                    advancedSettings: context.loc.sellAdvancedSettings,
                    advancedOptions: context.loc.sellAdvancedOptions,
                    replaceByFee: context.loc.sellReplaceByFeeActivated,
                    selectCoins: context.loc.sellSelectCoinsManually,
                    done: context.loc.sellDone,
                    feesUnavailable: context.loc.sellErrorFeesUnavailable,
                  ),
                  payjoinOffered: payjoinOffered(quoted.order, request.source),
                  amountSat: payinAmountSat(quoted.order),
                  exchangeRate: payinExchangeRate(quoted.order),
                  fiatCurrency: quoted.order.payoutCurrency,
                  onEvent: (event) => onEvent(SellSpendChanged(event)),
                ),
              ],
              status: status,
              canConfirm: spendOptionsChosen(spend) is SpendChosen,
              onConfirm: () => onEvent(SellConfirmPressed(now())),
              onRetry: () => onEvent(const SellRetryPressed()),
              onBack: () => onEvent(const SellBackPressed()),
            ),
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
              () => onEvent(const SellRetryPressed()),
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
      }),
    SellPaying(:final payin) => [
      switch (payin) {
        PayinRefusedByExchange(:final order, :final txid) => status(
          _payinKey,
          headline: (context) => context.loc.exchangePayinRefusedByExchange,
          message: (context) => [
            context.loc.sellOrderNumber,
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
              title: context.loc.sellTitle,
              state: payin,
              onEvent: (event) => onEvent(SellPayinChanged(event)),
              onBack: () => onEvent(const SellBackPressed()),
              externalLabels: (
                refreshIn: context.loc.sellPriceWillRefreshIn,
                copyInvoice: context.loc.sellCopyInvoice,
                showQr: context.loc.sellShowQrCode,
                qrTitle: context.loc.sellQrCode,
              ),
            ),
          ),
        ),
      },
    ],
    SellDone(:final order) => [
      page(
        _endKey,
        Builder(
          builder: (context) => ExchangeDoneHandoff(
            order: order,
            openOrder: openOrder,
            child: ExchangeOrderResult(
              order: order,
              title: order.isCompleted()
                  ? context.loc.detailsSoldBitcoin
                  : context.loc.detailsBitcoinSale,
              status: context.loc.exchangePayinReceived,
              onClose: () => onEvent(const SellDonePressed()),
              amount: exchangeDetailsBitcoin(
                context,
                order.payinAmount,
                unit: unit,
              ),
              unit: unit.code.toUpperCase(),
              fiat: exchangeDetailsFiat(
                context,
                order.payoutAmount,
                order.payoutCurrency,
              ),
              sign: BullAmountSign.debit,
              message: payinDoneMessage(
                context,
                order,
                balanceNote: order.isBalancePayout
                    ? context.loc.sellBalanceWillBeCredited
                    : null,
              ),
            ),
          ),
        ),
      ),
    ],
    SellSessionEnded() => [
      status(
        _endKey,
        message: (context) => context.loc.exchangeFlowSessionEnded,
        actions: (context) => [
          FlowAction(
            context.loc.closeDialogButton,
            () => onEvent(const SellDonePressed()),
          ),
        ],
      ),
    ],
    SellClosed() => [status(_endKey)],
  };
}

/// The rows of a quoted sell or payment order.
List<(String, String)> sellReviewRows(
  BuildContext context,
  Order order, {
  bool showPayin = true,
  bool showPayout = true,
}) => [
  if (showPayin)
    (
      context.loc.sellPayinAmount,
      '${order.payinAmount} ${order.payinCurrency}',
    ),
  if (showPayout)
    (
      context.loc.sellPayoutAmount,
      FormatAmount.fiat(order.payoutAmount, order.payoutCurrency),
    ),
  if (_rateOf(order) case (final rate, final currency))
    (context.loc.sellExchangeRate, FormatAmount.fiat(rate, currency)),
];

(double, String)? _rateOf(Order order) {
  final (amount, currency) = order is SellOrder
      ? (order.exchangeRateAmount, order.exchangeRateCurrency)
      : order is FiatPaymentOrder
      ? (order.exchangeRateAmount, order.exchangeRateCurrency)
      : (null, null);
  return amount == null ? null : (amount, currency ?? order.payoutCurrency);
}

String _balanceName(BuildContext context, FiatCurrency currency) =>
    switch (currency) {
      FiatCurrency.cad => context.loc.sellCadBalance,
      FiatCurrency.crc => context.loc.sellCrcBalance,
      FiatCurrency.eur => context.loc.sellEurBalance,
      FiatCurrency.usd => context.loc.sellUsdBalance,
      FiatCurrency.mxn => context.loc.sellMxnBalance,
      FiatCurrency.ars => context.loc.sellArsBalance,
      FiatCurrency.cop => context.loc.sellCopBalance,
    };
