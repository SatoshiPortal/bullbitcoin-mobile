import 'dart:async';

import 'package:bull_exchange/src/dca/presentation/dca_flow.dart';
import 'package:bull_exchange/src/dca/presentation/dca_flow_bloc.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_test/flutter_test.dart';

import '../dca_fixtures.dart';

final class _Calls {
  final log = <String>[];
  Completer<GatedWrite<ExchangeWrite<DcaPlan>>> answer = Completer();
  ExchangeRead<UserSummary> reread = ReadGot(buySummaryWith());
  bool addressThrows = false;

  DcaFlowCalls of(ExchangeSession session) => (
    loadContext: () async {
      log.add('load');
      return ReadGot(dcaContext);
    },
    rate: (market) async {
      log.add('rate ${market.currency.code}');
      return const ReadGot(50000.0);
    },
    receiveAddress: (wallet) async {
      log.add('address ${wallet.walletId}');
      if (addressThrows) throw Exception('wallet closed');
      return 'bc1qdefault';
    },
    create: (effect) async {
      log.add('create ${effect.attempt}');
      return ConfirmAnswered(effect.attempt, await answer.future);
    },
    readSummary: () async {
      log.add('summary');
      return reread;
    },
    activate: () async => log.add('activate'),
  );
}

Future<void> _settle() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late _Calls calls;
  late StreamController<ExchangeAccess> access;
  late DcaFlowBloc bloc;

  setUp(() {
    calls = _Calls();
    access = StreamController<ExchangeAccess>.broadcast();
    bloc = DcaFlowBloc(
      calls: calls.of,
      session: buySession,
      accessChanges: access.stream,
    );
  });

  tearDown(() async {
    await bloc.close();
    await access.close();
  });

  Future<void> send(List<DcaFlowEvent> events) async {
    for (final event in events) {
      bloc.add(event);
      await _settle();
    }
  }

  Future<void> toReview() async {
    await _settle();
    await send(const [
      DcaAmountChanged(AmountTyped('10')),
      DcaFrequencyPicked(DcaBuyFrequency.weekly),
      DcaContinuePressed(),
      DcaWalletChosen(dcaBitcoinWallet),
    ]);
  }

  test('loads, then creates once and turns the preference on', () async {
    await toReview();
    expect(calls.log, ['load', 'rate CAD', 'address w-btc']);
    expect(bloc.state, isA<DcaReview>());
    await send(const [DcaConfirmPressed(), DcaConfirmPressed()]);
    expect(calls.log.where((l) => l.startsWith('create')), ['create 1']);
    calls.answer.complete(
      GateAdmitted(WriteDone((bloc.state as DcaConfirming).plan)),
    );
    await _settle();
    expect(bloc.state, isA<DcaDone>());
    expect(calls.log.last, 'activate');
  });

  test('an unknown create re-reads the account', () async {
    await toReview();
    await send(const [DcaConfirmPressed()]);
    calls.reread = ReadGot(
      buySummaryWith().copyWith(
        dca: const UserDca(isActive: true, address: 'bc1qdefault'),
      ),
    );
    calls.answer.complete(const GateAdmitted(WriteOutcomeUnknown('lost')));
    await _settle();
    expect(calls.log, contains('summary'));
    expect(bloc.state, isA<DcaDone>());
    expect(calls.log.where((l) => l.startsWith('create')), ['create 1']);
  });

  test('an address read that throws leaves the wallet step usable', () async {
    calls.addressThrows = true;
    await toReview();
    final pick = bloc.state as DcaPayoutPick;
    expect(pick.resolving, isNull);
    expect(pick.addressUnavailable, isTrue);
  });

  test('the account read decides the context, whatever wallets are listed', () {
    final summary = buySummaryWith();
    final loaded = dcaContextOf(ReadGot(summary), const []);
    expect((loaded as ReadGot<DcaContext>).value.wallets, isEmpty);
    expect(
      dcaContextOf(
        const ReadSessionRejected(ExchangeSessionRejection.server),
        const [dcaBitcoinWallet],
      ),
      isA<ReadSessionRejected<DcaContext>>(),
    );
  });

  test('a session change ends the flow', () async {
    await _settle();
    access.add(const ExchangeAccessSignedOut(ExchangeEnvironment.mainnet));
    await _settle();
    expect(bloc.state, isA<DcaSessionEnded>());
  });
}
