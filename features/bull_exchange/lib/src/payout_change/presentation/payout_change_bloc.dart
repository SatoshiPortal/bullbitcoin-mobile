import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show BuyPayoutWallet;
import 'package:bull_exchange/src/exchange_answers.dart';
import 'package:bull_exchange/src/exchange_payout_wallet_choices.dart';
import 'package:bull_exchange/src/exchange_payout_wallets.dart';
import 'package:bull_exchange/src/payout_change/presentation/payout_change_flow.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:secrets/secrets.dart' show WalletRegistration;

/// The calls of the flow, bound to one session and order.
typedef PayoutChangeCalls = ({
  Future<ExchangeRead<PayoutChangeContext>> Function() load,
  Future<String?> Function(BuyPayoutWallet wallet) receiveAddress,
  Future<ConfirmAnswered<PayoutChangeTarget, BuyOrder>> Function(
    ConfirmSend<PayoutChangeTarget> effect,
  )
  change,
  Future<ExchangeRead<Order>> Function() readOrder,
});

PayoutChangeCalls payoutChangeCallsOf(
  Exchange exchange,
  ExchangeSession session,
  ExchangePayoutWallets payouts, {
  required String orderId,
}) {
  final orders = exchange.orders(session.environment);
  // The wallets offered, by id: an address is only read from a wallet the page
  // listed.
  final registrations = <String, WalletRegistration>{};
  Future<ExchangeRead<Order>> readOrder() async =>
      readOfResult(await orders.getOrder(orderId));
  return (
    load: () async {
      final BuyOrder order;
      switch (await readOrder()) {
        case ReadGot(value: final BuyOrder value):
          order = value;
        case ReadGot():
          return const ReadMalformed('not a buy order');
        case ReadMissing():
          return const ReadMissing();
        case ReadUnreachable(:final reason, :final isNetwork):
          return ReadUnreachable(reason, isNetwork: isNetwork);
        case ReadSessionRejected(:final why):
          return ReadSessionRejected(why);
        case ReadMalformed(:final reason):
          return ReadMalformed(reason);
      }
      // Without its wallets the app still takes a destination from elsewhere.
      final choices =
          await listExchangePayoutWallets(payouts, session.environment) ??
          const <ExchangePayoutWalletChoice>[];
      for (final (:wallet, :registration) in choices) {
        registrations[wallet.walletId] = registration;
      }
      return ReadGot(
        PayoutChangeContext(order, [
          for (final choice in choices) choice.wallet,
        ]),
      );
    },
    receiveAddress: (wallet) async => switch (registrations[wallet.walletId]) {
      final registration? => await payouts.receive(
        registration,
        advance: false,
      ),
      null => null,
    },
    change: (effect) => runServerConfirm(
      gate: exchange.writeGate,
      session: session,
      policy: payoutChangePolicy,
      effect: effect,
      confirm: (target) => orders.changeBuyPayout(
        target.orderId,
        network: target.destination.rail,
        destination: target.destination.address,
        isInvoice: target.destination is DestinationInvoice,
        ownerName: target.ownerName,
      ),
    ),
    readOrder: readOrder,
  );
}

/// Shell of [transitionPayoutChange]: applies events one at a time and runs
/// their effects.
class PayoutChangeBloc extends Bloc<PayoutChangeEvent, PayoutChangeState> {
  PayoutChangeBloc({
    required PayoutChangeCalls Function(ExchangeSession session) calls,
    required ExchangeSession? session,
    required Stream<ExchangeAccess> accessChanges,
  }) : this._(
         session == null ? null : calls(session),
         payoutChangeStart(signedIn: session != null),
         accessChanges.where((access) => access.signedInSession != session),
       );

  PayoutChangeBloc._(
    this._calls,
    PayoutChangeNext start,
    Stream<ExchangeAccess> sessionLost,
  ) : super(start.state) {
    on<PayoutChangeEvent>(_onEvent, transformer: sequential());
    _access = sessionLost.listen((_) {
      if (!isClosed) add(const PayoutChangeSessionLost());
    });
    _run(start.effects);
  }

  final PayoutChangeCalls? _calls;
  late final StreamSubscription<ExchangeAccess> _access;

  void _onEvent(PayoutChangeEvent event, Emitter<PayoutChangeState> emit) {
    final next = transitionPayoutChange(state, event);
    if (identical(next.state, state)) return;
    emit(next.state);
    _run(next.effects);
  }

  void _run(List<PayoutChangeEffect> effects) {
    final calls = _calls;
    if (calls == null) return;
    for (final effect in effects) {
      switch (effect) {
        case PayoutChangeLoad(:final attempt):
          _answer(calls.load().then((r) => PayoutChangeLoaded(attempt, r)));
        case PayoutChangeReadAddress(:final wallet):
          _answer(
            calls.receiveAddress(wallet).then(PayoutChangeAddressRead.new),
          );
        case PayoutChangeWrite(
          effect: final ConfirmSend<PayoutChangeTarget> send,
        ):
          _answer(calls.change(send).then(PayoutChangeAnswered.new));
        case PayoutChangeWrite(
          effect: ConfirmVerify(:final target, :final attempt),
        ):
          _answer(
            calls.readOrder().then(
              (read) => PayoutChangeAnswered(
                ConfirmVerified(attempt, payoutChangeCheck(target, read)),
              ),
            ),
          );
      }
    }
  }

  void _answer(Future<PayoutChangeEvent> answer) => unawaited(
    answer.then((event) {
      if (!isClosed) add(event);
    }),
  );

  @override
  Future<void> close() async {
    await _access.cancel();
    return super.close();
  }
}
