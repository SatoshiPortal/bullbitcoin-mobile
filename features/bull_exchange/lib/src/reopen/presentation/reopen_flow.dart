import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show
        BuyConfirmGateRefused,
        BuyConfirmNotApplied,
        BuyConfirmTarget,
        BuyQuoteLapsed,
        BuyReviewNotice,
        buyOutcomePolicy;
import 'package:bull_exchange/src/payin/payin_runner.dart' show PayinSpend;
import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/src/reopen/presentation/reopen_order.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow.dart'
    show sellOrderPolicy, sellPayinPolicy;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:meta/meta.dart';

typedef ReopenQuoteState = OrderStepState<void, Order>;
typedef ReopenConfirmState = ServerConfirmState<BuyConfirmTarget, BuyOrder>;
typedef ReopenFlowNext = StepNext<ReopenFlowState, ReopenFlowEffect>;

/// Takes an order that exists already, and is not paid for, through the same
/// confirmation and payment as a new one.
@immutable
sealed class ReopenFlowState {
  const ReopenFlowState();
}

/// Reading the order; [problem] says why it could not be.
final class ReopenLoading extends ReopenFlowState {
  final int attempt;
  final ReadProblem? problem;

  const ReopenLoading(this.attempt, {this.problem});
}

/// Choosing what pays: an order does not say which wallet it was made for.
final class ReopenSourcePick extends ReopenFlowState {
  final Order order;

  const ReopenSourcePick(this.order);
}

/// The quoted order, its price kept fresh, waiting for Confirm.
final class ReopenReview extends ReopenFlowState {
  final OrderQuoted<void, Order> quote;

  /// What pays; null for a purchase, paid from the balance.
  final PayinSource? source;
  final SpendOptionsState spend;
  final BuyReviewNotice? notice;

  const ReopenReview(
    this.quote, {
    this.source,
    this.spend = const SpendOptionsNone(),
    this.notice,
  });

  Order get order => quote.quoted.order;
}

/// Confirming a purchase.
final class ReopenConfirming extends ReopenFlowState {
  final BuyOrder order;
  final ReopenConfirmState confirm;

  const ReopenConfirming(this.order, this.confirm);
}

/// Paying a sale or payment.
final class ReopenPaying extends ReopenFlowState {
  final Order order;
  final PayinSource source;
  final SpendOptionsState spend;
  final PayinState<PayinSpend> payin;

  const ReopenPaying(this.order, this.source, this.spend, this.payin);
}

/// The exchange confirmed the purchase; its payout is watched.
final class ReopenBought extends ReopenFlowState {
  final BuyOrder order;
  final OutcomeWatchState<BuyOrder> watch;

  const ReopenBought(this.order, this.watch);
}

/// The exchange received the payment.
final class ReopenPaid extends ReopenFlowState {
  final Order order;
  final String? txid;

  const ReopenPaid(this.order, this.txid);
}

final class ReopenSessionEnded extends ReopenFlowState {
  const ReopenSessionEnded();
}

final class ReopenClosed extends ReopenFlowState {
  const ReopenClosed();
}

@immutable
sealed class ReopenFlowEvent {
  const ReopenFlowEvent();
}

final class ReopenLoaded extends ReopenFlowEvent {
  final int attempt;
  final ExchangeRead<Order> read;
  final DateTime at;

  const ReopenLoaded(this.attempt, this.read, this.at);
}

final class ReopenSourcePicked extends ReopenFlowEvent {
  final PayinSource source;

  const ReopenSourcePicked(this.source);
}

final class ReopenQuoteChanged extends ReopenFlowEvent {
  final OrderStepEvent<void, Order> event;

  const ReopenQuoteChanged(this.event);
}

final class ReopenSpendChanged extends ReopenFlowEvent {
  final SpendOptionsEvent event;

  const ReopenSpendChanged(this.event);
}

final class ReopenConfirmPressed extends ReopenFlowEvent {
  final DateTime at;

  const ReopenConfirmPressed(this.at);
}

final class ReopenConfirmChanged extends ReopenFlowEvent {
  final ServerConfirmEvent<BuyConfirmTarget, BuyOrder> event;

  const ReopenConfirmChanged(this.event);
}

final class ReopenPayinChanged extends ReopenFlowEvent {
  final PayinEvent<PayinSpend> event;

  const ReopenPayinChanged(this.event);
}

final class ReopenWatchChanged extends ReopenFlowEvent {
  final OutcomeWatchEvent<BuyOrder> event;

  const ReopenWatchChanged(this.event);
}

final class ReopenRetryPressed extends ReopenFlowEvent {
  const ReopenRetryPressed();
}

final class ReopenBackPressed extends ReopenFlowEvent {
  const ReopenBackPressed();
}

final class ReopenVisibilityChanged extends ReopenFlowEvent {
  final bool visible;

  const ReopenVisibilityChanged({required this.visible});
}

/// The account signed out or changed.
final class ReopenSessionLost extends ReopenFlowEvent {
  const ReopenSessionLost();
}

@immutable
sealed class ReopenFlowEffect {
  const ReopenFlowEffect();
}

final class ReopenLoad extends ReopenFlowEffect {
  final int attempt;

  const ReopenLoad(this.attempt);
}

final class ReopenQuoteEffect extends ReopenFlowEffect {
  final OrderStepEffect<void> effect;

  const ReopenQuoteEffect(this.effect);
}

final class ReopenSpendEffect extends ReopenFlowEffect {
  final SpendOptionsEffect effect;

  const ReopenSpendEffect(this.effect);
}

final class ReopenConfirmEffect extends ReopenFlowEffect {
  final ServerConfirmEffect<BuyConfirmTarget> effect;

  const ReopenConfirmEffect(this.effect);
}

final class ReopenPayinEffect extends ReopenFlowEffect {
  final PayinEffect<PayinSpend> effect;

  const ReopenPayinEffect(this.effect);
}

final class ReopenWatchEffect extends ReopenFlowEffect {
  final OutcomeWatchEffect effect;

  const ReopenWatchEffect(this.effect);
}

const _closed = ReopenFlowNext(ReopenClosed());

ReopenFlowNext reopenFlowStart(ExchangeSession? session) => session == null
    ? const ReopenFlowNext(ReopenSessionEnded())
    : const ReopenFlowNext(ReopenLoading(1), [ReopenLoad(1)]);

ReopenFlowNext transitionReopenFlow(
  ReopenFlowState state,
  ReopenFlowEvent event,
) {
  if (event is ReopenSessionLost) {
    return switch (state) {
      ReopenClosed() || ReopenSessionEnded() => ReopenFlowNext.stay(state),
      ReopenLoading() ||
      ReopenSourcePick() ||
      ReopenReview() ||
      ReopenConfirming() ||
      ReopenPaying() ||
      ReopenBought() ||
      ReopenPaid() => const ReopenFlowNext(ReopenSessionEnded()),
    };
  }
  return switch (state) {
    ReopenLoading() => _loading(state, event),
    ReopenSourcePick() => _sourcePick(state, event),
    ReopenReview() => _review(state, event),
    ReopenConfirming() => _confirming(state, event),
    ReopenPaying() => _paying(state, event),
    ReopenBought() => _bought(state, event),
    ReopenPaid() || ReopenSessionEnded() =>
      event is ReopenBackPressed ? _closed : ReopenFlowNext.stay(state),
    ReopenClosed() => ReopenFlowNext.stay(state),
  };
}

ReopenFlowNext _loading(ReopenLoading state, ReopenFlowEvent event) {
  switch (event) {
    case ReopenLoaded(:final attempt, :final read, :final at)
        when attempt == state.attempt:
      return switch (read) {
        ReadGot(:final value) => _opened(value, at),
        ReadSessionRejected() => const ReopenFlowNext(ReopenSessionEnded()),
        ReadMissing() || ReadUnreachable() || ReadMalformed() => ReopenFlowNext(
          ReopenLoading(attempt, problem: ReadProblem.of(read)),
        ),
      };
    case ReopenRetryPressed() when state.problem != null:
      final attempt = state.attempt + 1;
      return ReopenFlowNext(ReopenLoading(attempt), [ReopenLoad(attempt)]);
    case ReopenBackPressed():
      return _closed;
    case ReopenLoaded() ||
        ReopenSourcePicked() ||
        ReopenQuoteChanged() ||
        ReopenSpendChanged() ||
        ReopenConfirmPressed() ||
        ReopenConfirmChanged() ||
        ReopenPayinChanged() ||
        ReopenWatchChanged() ||
        ReopenRetryPressed() ||
        ReopenVisibilityChanged() ||
        ReopenSessionLost():
      return ReopenFlowNext.stay(state);
  }
}

/// An order that moved on meanwhile has nothing to confirm: its details,
/// under this flow, tell.
ReopenFlowNext _opened(Order order, DateTime at) {
  if (!isReopenable(order)) return _closed;
  if (order is BuyOrder) return _quoted(order);
  return switch (payinNetworkOf(order)) {
    null => _closed,
    // The app cannot pay a Lightning invoice here: always another wallet.
    BtcNetwork.lightning => _startPayin(
      order,
      const PayinFromExternal(BtcNetwork.lightning),
      const SpendOptionsNone(),
      null,
      at,
    ),
    BtcNetwork.bitcoin ||
    BtcNetwork.liquid => ReopenFlowNext(ReopenSourcePick(order)),
  };
}

ReopenFlowNext _sourcePick(ReopenSourcePick state, ReopenFlowEvent event) {
  switch (event) {
    case ReopenSourcePicked(:final source)
        when source.rail == payinNetworkOf(state.order):
      final spend = spendOptionsStart(source);
      final target = spendTargetFor(spend.state, state.order, source);
      final next = _quoted(state.order, source: source, spend: target.state);
      return ReopenFlowNext(next.state, [
        ...next.effects,
        for (final effect in [...spend.effects, ...target.effects])
          ReopenSpendEffect(effect),
      ]);
    case ReopenBackPressed():
      return _closed;
    case ReopenLoaded() ||
        ReopenSourcePicked() ||
        ReopenQuoteChanged() ||
        ReopenSpendChanged() ||
        ReopenConfirmPressed() ||
        ReopenConfirmChanged() ||
        ReopenPayinChanged() ||
        ReopenWatchChanged() ||
        ReopenRetryPressed() ||
        ReopenVisibilityChanged() ||
        ReopenSessionLost():
      return ReopenFlowNext.stay(state);
  }
}

/// The review of [order] with its price held until the deadline; one that
/// already passed refreshes it at once.
ReopenFlowNext _quoted(
  Order order, {
  PayinSource? source,
  SpendOptionsState spend = const SpendOptionsNone(),
}) => ReopenFlowNext(
  ReopenReview(
    OrderQuoted(QuotedOrder(order.orderId, order), const QuoteLive()),
    source: source,
    spend: spend,
  ),
  [ReopenQuoteEffect(OrderStartLockTimer(order.orderId))],
);

/// The review again with its price refreshed first: nothing was sent.
ReopenFlowNext _requoted(
  Order order, {
  PayinSource? source,
  SpendOptionsState spend = const SpendOptionsNone(),
  BuyReviewNotice? notice,
  List<ReopenFlowEffect> before = const [],
}) => ReopenFlowNext(
  ReopenReview(
    OrderQuoted(QuotedOrder(order.orderId, order), const QuoteRefreshing(0)),
    source: source,
    spend: spend,
    notice: notice,
  ),
  [...before, ReopenQuoteEffect(OrderRefresh(order.orderId))],
);

ReopenFlowNext _review(ReopenReview state, ReopenFlowEvent event) {
  final source = state.source;
  switch (event) {
    case ReopenQuoteChanged(:final event):
      return _reviewStep(state, event);
    case ReopenRetryPressed():
      return _reviewStep(state, const OrderRetryPressed());
    case ReopenSpendChanged(:final event) when source != null:
      final spend = transitionSpendOptions(state.spend, event);
      final target = spendTargetFor(spend.state, state.order, source);
      return ReopenFlowNext(
        ReopenReview(
          state.quote,
          source: source,
          spend: target.state,
          notice: state.notice,
        ),
        [
          for (final effect in [...spend.effects, ...target.effects])
            ReopenSpendEffect(effect),
        ],
      );
    case ReopenConfirmPressed(:final at) when state.quote.status is QuoteLive:
      return _commit(state, at);
    case ReopenBackPressed():
      final stop = ReopenQuoteEffect(OrderStopTimers(state.order.orderId));
      // A wallet was picked: back to the wallets.
      return source == null || source.rail == BtcNetwork.lightning
          ? ReopenFlowNext(const ReopenClosed(), [stop])
          : ReopenFlowNext(ReopenSourcePick(state.order), [stop]);
    case ReopenLoaded() ||
        ReopenSourcePicked() ||
        ReopenSpendChanged() ||
        ReopenConfirmPressed() ||
        ReopenConfirmChanged() ||
        ReopenPayinChanged() ||
        ReopenWatchChanged() ||
        ReopenVisibilityChanged() ||
        ReopenSessionLost():
      return ReopenFlowNext.stay(state);
  }
}

ReopenFlowNext _reviewStep(
  ReopenReview state,
  OrderStepEvent<void, Order> event,
) {
  final next = transitionOrderStep(sellOrderPolicy, state.quote, event);
  final effects = <ReopenFlowEffect>[
    for (final effect in next.effects) ReopenQuoteEffect(effect),
  ];
  final source = state.source;
  switch (next.state) {
    case final OrderQuoted<void, Order> quote:
      final target = source == null
          ? null
          : spendTargetFor(state.spend, quote.quoted.order, source);
      return ReopenFlowNext(
        ReopenReview(
          quote,
          source: source,
          spend: target?.state ?? state.spend,
          notice: state.notice,
        ),
        [
          ...effects,
          for (final effect in target?.effects ?? const <SpendOptionsEffect>[])
            ReopenSpendEffect(effect),
        ],
      );
    case OrderSessionEnded():
      return ReopenFlowNext(const ReopenSessionEnded(), effects);
    // Only a create, a commit or a Back leads here; none is sent.
    case OrderCreating() ||
        OrderWriteRefused() ||
        OrderCreateFailed() ||
        OrderVerifying() ||
        OrderUnverified() ||
        OrderPlaced() ||
        OrderCommitted() ||
        OrderAmountRefused() ||
        OrderLeft():
      return ReopenFlowNext.stay(state);
  }
}

ReopenFlowNext _commit(ReopenReview state, DateTime at) {
  final order = state.order;
  final stop = ReopenQuoteEffect(OrderStopTimers(order.orderId));
  final source = state.source;
  if (source != null) {
    return switch (spendOptionsChosen(state.spend)) {
      // Never a default fee.
      SpendNotChosen() => ReopenFlowNext.stay(state),
      SpendChosen(:final options) => _startPayin(
        order,
        source,
        state.spend,
        options,
        at,
        before: [stop],
      ),
    };
  }
  if (order is! BuyOrder) return ReopenFlowNext.stay(state);
  final deadline = order.confirmationDeadline;
  if (deadline != null && !at.isBefore(deadline)) {
    return _requoted(order, notice: const BuyQuoteLapsed(), before: [stop]);
  }
  return _confirmNext(
    order,
    serverConfirmStart(BuyConfirmTarget(order)),
    before: [stop],
  );
}

ReopenFlowNext _confirming(ReopenConfirming state, ReopenFlowEvent event) {
  final ServerConfirmEvent<BuyConfirmTarget, BuyOrder> step;
  switch (event) {
    case ReopenConfirmChanged(:final event):
      step = event;
    case ReopenRetryPressed():
      step = const ConfirmRetryPressed();
    case ReopenBackPressed():
      step = const ConfirmBackPressed();
    case ReopenLoaded() ||
        ReopenSourcePicked() ||
        ReopenQuoteChanged() ||
        ReopenSpendChanged() ||
        ReopenConfirmPressed() ||
        ReopenPayinChanged() ||
        ReopenWatchChanged() ||
        ReopenVisibilityChanged() ||
        ReopenSessionLost():
      return ReopenFlowNext.stay(state);
  }
  final next = transitionServerConfirm(state.confirm, step);
  return identical(next.state, state.confirm) && next.effects.isEmpty
      ? ReopenFlowNext.stay(state)
      : _confirmNext(state.order, next);
}

ReopenFlowNext _confirmNext(
  BuyOrder order,
  ServerConfirmNext<BuyConfirmTarget, BuyOrder> next, {
  List<ReopenFlowEffect> before = const [],
}) => switch (next.state) {
  ConfirmConfirmed(:final confirmed) => _watchNext(
    outcomeWatchStart(buyOutcomePolicy, confirmed),
  ),
  ConfirmFailed(:final problem) => _requoted(
    order,
    notice: BuyConfirmNotApplied(problem),
  ),
  ConfirmWriteRefused(:final refusal) => _requoted(
    order,
    notice: BuyConfirmGateRefused(refusal),
  ),
  ConfirmSessionEnded() => const ReopenFlowNext(ReopenSessionEnded()),
  // It may have gone through: never offered again.
  ConfirmLeft() => _closed,
  ConfirmConfirming() ||
  ConfirmVerifying() ||
  ConfirmUnverified() => ReopenFlowNext(ReopenConfirming(order, next.state), [
    ...before,
    for (final effect in next.effects) ReopenConfirmEffect(effect),
  ]),
};

ReopenFlowNext _bought(ReopenBought state, ReopenFlowEvent event) {
  final OutcomeWatchEvent<BuyOrder> step;
  switch (event) {
    case ReopenWatchChanged(:final event):
      step = event;
    case ReopenVisibilityChanged(:final visible):
      step = WatchVisibilityChanged(visible: visible);
    case ReopenBackPressed():
      return ReopenFlowNext(const ReopenClosed(), [
        ReopenWatchEffect(WatchStop(state.order.orderId)),
      ]);
    case ReopenLoaded() ||
        ReopenSourcePicked() ||
        ReopenQuoteChanged() ||
        ReopenSpendChanged() ||
        ReopenConfirmPressed() ||
        ReopenConfirmChanged() ||
        ReopenPayinChanged() ||
        ReopenRetryPressed() ||
        ReopenSessionLost():
      return ReopenFlowNext.stay(state);
  }
  final next = transitionOutcomeWatch(buyOutcomePolicy, state.watch, step);
  return identical(next.state, state.watch) && next.effects.isEmpty
      ? ReopenFlowNext.stay(state)
      : _watchNext(next);
}

ReopenFlowNext _watchNext(OutcomeWatchNext<BuyOrder> next) {
  final effects = [
    for (final effect in next.effects) ReopenWatchEffect(effect),
  ];
  return switch (next.state) {
    WatchSessionEnded() => ReopenFlowNext(const ReopenSessionEnded(), effects),
    WatchLeft() => ReopenFlowNext(const ReopenClosed(), effects),
    WatchWatching(:final order) ||
    WatchPaused(:final order) ||
    WatchDone(:final order) ||
    WatchReceipt(:final order) ||
    WatchFailed(:final order) ||
    WatchUnreadable(:final order) ||
    WatchTimedOut(
      :final order,
    ) => ReopenFlowNext(ReopenBought(order, next.state), effects),
  };
}

ReopenFlowNext _startPayin(
  Order order,
  PayinSource source,
  SpendOptionsState spend,
  PayinSpendOptions? options,
  DateTime at, {
  List<ReopenFlowEffect> before = const [],
}) => _payinNext(
  order,
  source,
  spend,
  payinStart<PayinSpend>(
    sellPayinPolicy,
    order: order,
    source: source,
    now: at,
    options: options,
  ),
  before: before,
);

ReopenFlowNext _paying(ReopenPaying state, ReopenFlowEvent event) {
  final payin = state.payin;
  final PayinEvent<PayinSpend> step;
  switch (event) {
    case ReopenPayinChanged(:final event):
      step = event;
    case ReopenRetryPressed():
      step = const PayinRetryPressed();
    case ReopenVisibilityChanged(:final visible):
      step = PayinWatchEvent(WatchVisibilityChanged(visible: visible));
    case ReopenBackPressed():
      // The payin's own ends offer no new send.
      if (payin is PayinRefusedByExchange ||
          payin is PayinOrderEnded ||
          payin is PayinDepositRefused) {
        return _closed;
      }
      step = const PayinBackPressed();
    case ReopenLoaded() ||
        ReopenSourcePicked() ||
        ReopenQuoteChanged() ||
        ReopenSpendChanged() ||
        ReopenConfirmPressed() ||
        ReopenConfirmChanged() ||
        ReopenWatchChanged() ||
        ReopenSessionLost():
      return ReopenFlowNext.stay(state);
  }
  final next = transitionPayin(sellPayinPolicy, payin, step);
  return identical(next.state, payin) && next.effects.isEmpty
      ? ReopenFlowNext.stay(state)
      : _payinNext(state.order, state.source, state.spend, next);
}

ReopenFlowNext _payinNext(
  Order order,
  PayinSource source,
  SpendOptionsState spend,
  PayinNext<PayinSpend> next, {
  List<ReopenFlowEffect> before = const [],
}) {
  final effects = [
    ...before,
    for (final effect in next.effects) ReopenPayinEffect(effect),
  ];
  return switch (next.state) {
    PayinCompleted(:final order, :final txid) => ReopenFlowNext(
      ReopenPaid(order, txid),
      effects,
    ),
    // The deadline passed with nothing sent: Confirm waits for a new price.
    PayinQuoteLapsed(:final order) => _requoted(
      order,
      source: source,
      spend: spend,
      before: effects,
    ),
    // Nothing was sent. The invoice opened with no review before it.
    PayinLeft() when source.rail == BtcNetwork.lightning => ReopenFlowNext(
      const ReopenClosed(),
      effects,
    ),
    PayinLeft() => _requoted(
      order,
      source: source,
      spend: spend,
      before: effects,
    ),
    PayinLeftPending() => ReopenFlowNext(const ReopenClosed(), effects),
    PayinSessionEnded() => ReopenFlowNext(const ReopenSessionEnded(), effects),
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
    PayinRefusedByExchange() ||
    PayinOrderEnded() ||
    PayinDepositRefused() => ReopenFlowNext(
      ReopenPaying(order, source, spend, next.state),
      effects,
    ),
  };
}
