import 'dart:async';

import 'package:clock/clock.dart';
import 'package:fees/fees.dart';
import 'package:bull_exchange/src/payin/payin_runner.dart';
import 'package:bull_exchange/src/payout/payout_requirements_runner.dart';
import 'package:bull_exchange/src/payin/app_wallet_funds.dart';
import 'package:bull_exchange/src/payin/payin_funds.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow_bloc.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork;

import '../sell_fixtures.dart';

final class _Calls {
  final log = <String>[];
  bool maxThrows = false;

  /// What Continue's funds read answers; null never answers.
  Future<AppWalletFunds>? Function() funds = () async =>
      const AppWalletBalance(balanceSats: 150000, maxSats: 150000);

  PayoutRequirementsCalls get requirements => (
    loadVirtualIban: () => throw StateError('no virtual IBAN in this test'),
    createVirtualIban: () => throw StateError('no virtual IBAN in this test'),
    findVirtualIban: () => throw StateError('no virtual IBAN in this test'),
    payeeStatus: (_) => throw StateError('no payee in this test'),
    activatePayee: (_) => throw StateError('no payee in this test'),
  );

  PayinCalls get payin => (
    build: (effect) async {
      log.add('build ${effect.walletId}');
      return const PayinBuildFailed(PayinBuildProblem.insufficientFunds);
    },
    send: (built) async => throw StateError('not sent in this test'),
    readOrder: (orderId) async => ReadGot(sellOrder()),
    txSeen: (txid) async => null,
    watchPayjoin: (sessionId) => const Stream.empty(),
    retryPayjoin: (sessionId) async {},
  );

  SellFlowCalls of(ExchangeSession session) => (
    loadContext: () async {
      log.add('load');
      return ReadGot(sellContext);
    },
    max: (source) async {
      log.add('max ${source.walletId}');
      if (maxThrows) throw Exception('fee service down');
      return 150000;
    },
    funds: (source) {
      log.add('funds ${source.walletId}');
      return funds() ?? Completer<AppWalletFunds>().future;
    },
    rate: (market) async {
      log.add('rate ${market.currency.code}');
      return const ReadGot(50000.0);
    },
    create: (effect) async {
      log.add('create ${effect.attempt}');
      return OrderCreateAnswered(
        effect.attempt,
        GateAdmitted(WriteDone<Order>(sellOrder())),
      );
    },
    findCreated: (request, sentAt) async => const ReadMissing(),
    refresh: (order) async {
      log.add('refresh ${order.orderId}');
      return ReadGot<Order>(sellOrder());
    },
    requirements: requirements,
    payin: payin,
    spend: (
      fees: () async {
        log.add('fees');
        return sellFees;
      },
      coins: (walletId) async => const [],
      presets: (shape, fees) async => const {},
      custom: (shape, fee) async => const BitcoinFeePreviewSlot(),
    ),
    gate: ExchangeWriteGate(),
  );
}

Future<void> _settle() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test(
    'a witnessed choice revoked before handling cannot create a Sell order',
    () => withClock(Clock.fixed(sellNow), () async {
      final calls = _Calls();
      final bloc = SellFlowBloc(
        calls: calls.of,
        session: sellSession,
        accessChanges: const Stream.empty(),
      );
      addTearDown(bloc.close);
      await _settle();
      bloc.add(const SellAmountChanged(AmountTyped('10')));
      await _settle();
      expect(bloc.state, isA<SellAmount>());
      var live = true;
      bloc.add(
        SellSourcePicked(
          PayinFromAppWallet.witnessed(
            PayinWalletWitness(
              walletId: sellAppWallet.walletId,
              network: BitcoinNetwork.mainnet,
              generation: 1,
              currentReceipt: () => live ? true : null,
            ),
          ),
        ),
      );
      live = false;
      await _settle();
      // The revoked choice is refused; the preselected wallet stays.
      expect((bloc.state as SellAmount).source, sellAppWallet);
      expect(calls.log.where((call) => call.startsWith('create')), isEmpty);
    }),
  );

  test(
    'creates once, then Confirm builds the payin from the wallet',
    () => withClock(Clock.fixed(sellNow), () async {
      final calls = _Calls();
      final bloc = SellFlowBloc(
        calls: calls.of,
        session: sellSession,
        accessChanges: const Stream.empty(),
      );
      addTearDown(bloc.close);
      await _settle();
      for (final event in [
        const SellAmountChanged(AmountTyped('10')),
        const SellSourcePicked(sellAppWallet),
        const SellAmountChanged(AmountContinuePressed()),
      ]) {
        bloc.add(event);
      }
      // Continue reads the wallet's funds before the payout.
      await _settle();
      bloc.add(const SellPayoutPicked(SellPayoutChoice.balance));
      await _settle();
      expect(bloc.state, isA<SellOrdering>());
      expect(
        (bloc.state as SellOrdering).order,
        isA<OrderQuoted<SellRequest, Order>>(),
      );
      bloc
        ..add(SellConfirmPressed(sellNow))
        ..add(SellConfirmPressed(sellNow));
      await _settle();
      expect(calls.log, [
        'load',
        'rate CAD',
        'funds w-1',
        'create 1',
        'fees',
        'build w-1',
      ]);
      expect(
        (bloc.state as SellPaying).payin,
        isA<PayinSendFailed<PayinSpend>>(),
      );
    }),
  );

  test('Max reads the picked wallet and enters what it can sell', () async {
    final calls = _Calls();
    final bloc = SellFlowBloc(
      calls: calls.of,
      session: sellSession,
      accessChanges: const Stream.empty(),
    );
    addTearDown(bloc.close);
    await _settle();
    bloc.add(const SellMaxPressed());
    await _settle();
    expect(calls.log, contains('max ${sellAppWallet.walletId}'));
    final state = bloc.state as SellAmount;
    // 150 000 sats at 50 000 CAD/BTC.
    expect((state.amount as AmountEditing).draft.text, '75.00');
    expect(state.maxUnavailable, isFalse);
  });

  test('a Max read that throws says the max is unavailable', () async {
    final calls = _Calls()..maxThrows = true;
    final bloc = SellFlowBloc(
      calls: calls.of,
      session: sellSession,
      accessChanges: const Stream.empty(),
    );
    addTearDown(bloc.close);
    await _settle();
    bloc.add(const SellMaxPressed());
    await _settle();
    final state = bloc.state as SellAmount;
    expect(state.maxUnavailable, isTrue);
    expect((state.amount as AmountEditing).draft.text, '');
  });

  // A failed read reached Continue as an empty wallet ("up to 0 sats") and
  // held a funded wallet on the amount: it goes on to the payout instead.
  test('Continue on a wallet that cannot be read goes on', () async {
    final calls = _Calls()..funds = () async => const AppWalletUnreadable();
    final bloc = SellFlowBloc(
      calls: calls.of,
      session: sellSession,
      accessChanges: const Stream.empty(),
    );
    addTearDown(bloc.close);
    await _settle();
    bloc
      ..add(const SellAmountChanged(AmountTyped('10')))
      ..add(const SellAmountChanged(AmountContinuePressed()));
    await _settle();
    expect(bloc.state, isA<SellPayoutPick>());
  });

  test('a funds read that never answers stops spinning and goes on', () {
    fakeAsync((async) {
      final calls = _Calls()..funds = () => null;
      final bloc = SellFlowBloc(
        calls: calls.of,
        session: sellSession,
        accessChanges: const Stream.empty(),
      );
      async.flushMicrotasks();
      bloc
        ..add(const SellAmountChanged(AmountTyped('10')))
        ..add(const SellAmountChanged(AmountContinuePressed()));
      async.flushMicrotasks();
      expect((bloc.state as SellAmount).funds, isA<PayinFundsChecking>());
      async
        ..elapse(payinFundsTimeout)
        ..flushMicrotasks();
      expect(bloc.state, isA<SellPayoutPick>());
      unawaited(bloc.close());
      async.flushMicrotasks();
    });
  });

  test('a session change ends the flow', () async {
    final access = StreamController<ExchangeAccess>();
    final bloc = SellFlowBloc(
      calls: _Calls().of,
      session: sellSession,
      accessChanges: access.stream,
    );
    addTearDown(bloc.close);
    await _settle();
    access.add(const ExchangeAccessSignedOut(ExchangeEnvironment.mainnet));
    await _settle();
    expect(bloc.state, isA<SellSessionEnded>());
    await access.close();
  });
}
