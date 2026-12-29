import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show BuyPayoutWallet;
import 'package:bull_exchange/src/dca/presentation/dca_flow.dart';
import 'package:bull_exchange/src/exchange_answers.dart';
import 'package:bull_exchange/src/exchange_payout_wallet_choices.dart';
import 'package:bull_exchange/src/exchange_payout_wallets.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show WalletRegistration;

/// The calls of the DCA flow, bound to one session.
typedef DcaFlowCalls = ({
  Future<ExchangeRead<DcaContext>> Function() loadContext,
  Future<ExchangeRead<double>> Function(Market market) rate,
  Future<String?> Function(BuyPayoutWallet wallet) receiveAddress,
  Future<ConfirmAnswered<DcaPlan, DcaPlan>> Function(
    ConfirmSend<DcaPlan> effect,
  )
  create,
  Future<ExchangeRead<UserSummary>> Function() readSummary,
  Future<void> Function() activate,
});

DcaFlowCalls dcaFlowCallsOf(
  Exchange exchange,
  ExchangeSession session,
  ExchangePayoutWallets payouts,
) {
  // The wallets offered, by id: an address is only read from a wallet the flow listed.
  final registrations = <String, WalletRegistration>{};
  // Every run pays the same address, so it is a new one; coming back to a wallet in this flow reuses it.
  final addresses = <String, String>{};
  final orders = exchange.orders(session.environment);
  return (
    loadContext: () async {
      final (summary, choices) = await (
        exchange.getUserSummary(session.environment).then(readOfResult),
        listExchangePayoutWallets(payouts, session.environment),
      ).wait;
      // The account read decides the outcome. Wallets that cannot be listed are offered as none: a Lightning or an external address can still be chosen.
      if (choices == null) log.warning('DCA payout wallets unavailable');
      final listed = choices ?? const <ExchangePayoutWalletChoice>[];
      for (final (:wallet, :registration) in listed) {
        registrations[wallet.walletId] = registration;
      }
      return dcaContextOf(summary, [
        for (final choice in listed) choice.wallet,
      ]);
    },
    rate: (market) async =>
        switch (await exchange.limitOrders.getRate(market.currency.code)) {
          Ok(:final value) => ReadGot(value.indexPrice),
          Err(:final failure) => readOfExchangeFailure(failure),
        },
    receiveAddress: (wallet) async {
      final known = addresses[wallet.walletId];
      if (known != null) return known;
      final registration = registrations[wallet.walletId];
      if (registration == null) return null;
      final address = await payouts.receive(registration, advance: true);
      if (address != null) addresses[wallet.walletId] = address;
      return address;
    },
    create: (effect) => runServerConfirm(
      gate: exchange.writeGate,
      session: session,
      policy: dcaConfirmPolicy,
      effect: effect,
      confirm: (plan) async => switch (await orders.createDca(
        amount: plan.fiat,
        currency: plan.currency,
        frequency: plan.frequency,
        network: plan.payout.network,
        address: plan.payout.address,
      )) {
        WriteDone() => WriteDone(plan),
        WriteRefused(:final reason) => WriteRefused(reason),
        WriteNotSent(:final reason) => WriteNotSent(reason),
        WriteSessionRejected() => const WriteSessionRejected(),
        WriteOutcomeUnknown(:final reason) => WriteOutcomeUnknown(reason),
      },
    ),
    readSummary: () async =>
        readOfResult(await exchange.getUserSummary(session.environment)),
    activate: () async {
      // The recurring buy exists either way; the preference is best-effort.
      final enabled = await exchange.updateCurrentPreferences(
        const ExchangePreferencesPatch(dcaEnabled: true),
      );
      if (enabled case Err(:final failure)) {
        log.warning(
          'DCA created but enabling the preference failed',
          error: failure.runtimeType,
        );
      }
    },
  );
}

/// The flow's context from the account read and the app wallets offered.
ExchangeRead<DcaContext> dcaContextOf(
  ExchangeRead<UserSummary> summary,
  List<BuyPayoutWallet> wallets,
) => switch (summary) {
  ReadGot(:final value) => ReadGot(
    DcaContext(summary: value, wallets: wallets),
  ),
  ReadMissing() => const ReadMissing(),
  ReadUnreachable(:final reason, :final isNetwork) => ReadUnreachable(
    reason,
    isNetwork: isNetwork,
  ),
  ReadSessionRejected(:final why) => ReadSessionRejected(why),
  ReadMalformed(:final reason) => ReadMalformed(reason),
};

/// Shell of [transitionDcaFlow]: applies events one at a time, emits the
/// new state and runs its effects, each answer tagged with its attempt or
/// ticket.
class DcaFlowBloc extends Bloc<DcaFlowEvent, DcaFlowState> {
  DcaFlowBloc({
    required DcaFlowCalls Function(ExchangeSession session) calls,
    required ExchangeSession? session,
    required Stream<ExchangeAccess> accessChanges,
  }) : this._(
         session == null ? null : calls(session),
         accessChanges,
         dcaFlowStart(session),
       );

  DcaFlowBloc._(
    this._calls,
    Stream<ExchangeAccess> accessChanges,
    DcaFlowNext start,
  ) : super(start.state) {
    on<DcaFlowEvent>(_onEvent, transformer: sequential());
    _access = accessChanges.listen((access) {
      if (!isClosed) add(DcaSessionChanged(access.signedInSession));
    });
    _run(start.effects);
  }

  final DcaFlowCalls? _calls;
  late final StreamSubscription<ExchangeAccess> _access;

  void _onEvent(DcaFlowEvent event, Emitter<DcaFlowState> emit) {
    final before = state;
    final next = transitionDcaFlow(before, event);
    if (identical(next.state, before) && next.effects.isEmpty) return;
    if (!identical(next.state, before)) emit(next.state);
    _run(next.effects);
  }

  void _run(List<DcaFlowEffect> effects) {
    final calls = _calls;
    if (calls == null) return;
    for (final effect in effects) {
      switch (effect) {
        case DcaLoadContext(:final attempt):
          _answer(
            calls.loadContext().then((r) => DcaContextLoaded(attempt, r)),
          );
        case DcaReloadForDetour():
          _answer(calls.loadContext().then(DcaDetourLoaded.new));
        case DcaFetchRate(:final market):
          _answer(
            calls
                .rate(market)
                .then((r) => DcaAmountChanged(AmountRateArrived(market, r))),
          );
        case DcaReadWalletAddress(:final wallet):
          _answer(
            calls
                .receiveAddress(wallet)
                // A read that throws gave no address: the step says so instead of waiting forever.
                .onError<Exception>((_, _) => null)
                .then((address) => DcaWalletAddressRead(wallet, address)),
          );
        case DcaConfirmEffect(effect: final ConfirmSend<DcaPlan> send):
          _answer(calls.create(send).then(DcaConfirmChanged.new));
        case DcaConfirmEffect(
          effect: ConfirmVerify(:final target, :final attempt),
        ):
          _answer(
            calls.readSummary().then(
              (read) => DcaConfirmChanged(
                ConfirmVerified(attempt, dcaConfirmCheck(target, read)),
              ),
            ),
          );
        case DcaActivated():
          unawaited(calls.activate());
      }
    }
  }

  void _answer(Future<DcaFlowEvent> answer) {
    unawaited(
      answer.then((event) {
        if (!isClosed) add(event);
      }),
    );
  }

  @override
  Future<void> close() async {
    await _access.cancel();
    return super.close();
  }
}
