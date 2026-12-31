import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show buyConfirmCheck, buyConfirmPolicy, BuyConfirmTarget;
import 'package:bull_exchange/src/exchange_answers.dart';
import 'package:bull_exchange/src/payin/outcome_watch_runner.dart';
import 'package:bull_exchange/src/payin/payin_runner.dart';
import 'package:bull_exchange/src/payin/payin_spend_calls.dart';
import 'package:bull_exchange/src/payin/spend_options_runner.dart';
import 'package:bull_exchange/src/reopen/presentation/reopen_flow.dart';
import 'package:bull_exchange/src/reopen/presentation/reopen_order.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The calls of the reopen flow, bound to one session and order.
typedef ReopenFlowCalls = ({
  Future<ExchangeRead<Order>> Function() readOrder,
  Future<ExchangeRead<Order>> Function(Order order) refresh,
  Future<ConfirmAnswered<BuyConfirmTarget, BuyOrder>> Function(
    ConfirmSend<BuyConfirmTarget> effect,
  )
  confirm,
  PayinCalls payin,
  SpendOptionsCalls spend,
  ExchangeWriteGate gate,
});

ReopenFlowCalls reopenFlowCallsOf(
  Exchange exchange,
  ExchangeSession session,
  PayinWalletServices wallets, {
  required String orderId,
}) {
  final orders = exchange.orders(session.environment);
  return (
    readOrder: () async => readOfResult(await orders.getOrder(orderId)),
    refresh: (order) async => _repriced(
      readOfResult<Order>(switch (order) {
        BuyOrder() => await orders.refreshBuyOrder(orderId),
        FiatPaymentOrder() => await orders.refreshPayOrder(orderId),
        _ => await orders.refreshSellOrder(orderId),
      }),
    ),
    confirm: (effect) => runServerConfirm(
      gate: exchange.writeGate,
      session: session,
      policy: buyConfirmPolicy,
      effect: effect,
      confirm: (target) => orders.confirmBuyOrder(target.order.orderId),
    ),
    payin: payinCallsOf(exchange, session, wallets),
    spend: spendOptionsCallsOf(session, wallets),
    gate: exchange.writeGate,
  );
}

/// The exchange answers an order it cannot price again as it stands: that is
/// no new price, and is never shown as one.
ExchangeRead<Order> _repriced(ExchangeRead<Order> read) => switch (read) {
  ReadGot(:final value) when !isReopenable(value) => const ReadMalformed(
    'no new price',
  ),
  _ => read,
};

/// Shell of [transitionReopenFlow]: applies events one at a time, emits the
/// new state and runs its effects.
class ReopenFlowBloc extends Bloc<ReopenFlowEvent, ReopenFlowState> {
  ReopenFlowBloc({
    required ReopenFlowCalls Function(ExchangeSession session) calls,
    required ExchangeSession? session,
    required Stream<ExchangeAccess> accessChanges,
  }) : this._(
         session,
         session == null ? null : calls(session),
         accessChanges,
         reopenFlowStart(session),
       );

  ReopenFlowBloc._(
    ExchangeSession? session,
    this._calls,
    Stream<ExchangeAccess> accessChanges,
    ReopenFlowNext start,
  ) : super(start.state) {
    on<ReopenFlowEvent>(_onEvent, transformer: sequential());
    final calls = _calls;
    if (calls != null && session != null) {
      _payin = PayinRunner(
        calls.payin,
        calls.gate,
        session,
        (event) => _send(ReopenPayinChanged(event)),
      );
      _spend = SpendOptionsRunner(
        calls.spend,
        (event) => _send(ReopenSpendChanged(event)),
      );
      _watch = OutcomeWatchRunner(
        (_) async => switch (await calls.readOrder()) {
          ReadGot(value: final BuyOrder order) => ReadGot(order),
          ReadGot() => const ReadMalformed('not a buy order'),
          ReadMissing() => const ReadMissing(),
          ReadUnreachable(:final reason, :final isNetwork) => ReadUnreachable(
            reason,
            isNetwork: isNetwork,
          ),
          ReadSessionRejected(:final why) => ReadSessionRejected(why),
          ReadMalformed(:final reason) => ReadMalformed(reason),
        },
        (event) => _send(ReopenWatchChanged(event)),
      );
    }
    _access = accessChanges.listen((access) {
      if (access.signedInSession != session) _send(const ReopenSessionLost());
    });
    _run(start.effects);
  }

  final ReopenFlowCalls? _calls;
  PayinRunner? _payin;
  SpendOptionsRunner? _spend;
  OutcomeWatchRunner<BuyOrder>? _watch;
  late final StreamSubscription<ExchangeAccess> _access;
  Timer? _quoteTimer;

  void _onEvent(ReopenFlowEvent event, Emitter<ReopenFlowState> emit) {
    final next = transitionReopenFlow(state, event);
    if (!identical(next.state, state)) emit(next.state);
    _run(next.effects);
  }

  void _run(List<ReopenFlowEffect> effects) {
    final calls = _calls;
    if (calls == null) return;
    for (final effect in effects) {
      switch (effect) {
        case ReopenLoad(:final attempt):
          _answer(
            calls.readOrder().then(
              (read) => ReopenLoaded(attempt, read, clock.now()),
            ),
          );
        case ReopenQuoteEffect(:final effect):
          _quote(calls, effect);
        case ReopenSpendEffect(:final effect):
          _spend?.run([effect]);
        case ReopenPayinEffect(:final effect):
          _payin?.run([effect]);
        case ReopenWatchEffect(:final effect):
          _watch?.run(effect);
        case ReopenConfirmEffect(:final effect):
          _confirm(calls, effect);
      }
    }
  }

  void _quote(ReopenFlowCalls calls, OrderStepEffect<void> effect) {
    final order = switch (state) {
      ReopenReview(:final order) => order,
      _ => null,
    };
    switch (effect) {
      case OrderStartLockTimer(:final orderId):
        final deadline = order?.confirmationDeadline;
        if (deadline == null) break;
        final left = deadline.difference(clock.now());
        _arm(left.isNegative ? Duration.zero : left, OrderLockDue(orderId));
      case OrderRefresh(:final orderId):
        if (order == null) break;
        _answer(
          calls
              .refresh(order)
              .then((r) => ReopenQuoteChanged(OrderRefreshed(orderId, r))),
        );
      case OrderScheduleRefreshRetry(:final orderId):
        _arm(const Duration(seconds: 5), OrderRetryDue(orderId));
      case OrderStopTimers():
        _quoteTimer?.cancel();
      // The order exists already and stays when the flow closes.
      case OrderSendCreate() || OrderFindCreated() || OrderRelease():
        break;
    }
  }

  void _arm(Duration after, OrderStepEvent<void, Order> event) {
    _quoteTimer?.cancel();
    _quoteTimer = Timer(after, () => _send(ReopenQuoteChanged(event)));
  }

  void _confirm(
    ReopenFlowCalls calls,
    ServerConfirmEffect<BuyConfirmTarget> effect,
  ) {
    switch (effect) {
      case final ConfirmSend<BuyConfirmTarget> send:
        _answer(calls.confirm(send).then(ReopenConfirmChanged.new));
      case ConfirmVerify(:final attempt):
        _answer(
          calls.readOrder().then(
            (read) => ReopenConfirmChanged(
              ConfirmVerified(attempt, buyConfirmCheck(read)),
            ),
          ),
        );
    }
  }

  void _answer(Future<ReopenFlowEvent> answer) => unawaited(answer.then(_send));

  void _send(ReopenFlowEvent event) {
    if (!isClosed) add(event);
  }

  @override
  Future<void> close() async {
    _quoteTimer?.cancel();
    _payin?.close();
    _spend?.close();
    _watch?.close();
    await _access.cancel();
    return super.close();
  }
}
