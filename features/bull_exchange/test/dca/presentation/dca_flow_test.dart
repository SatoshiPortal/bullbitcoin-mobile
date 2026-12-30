import 'package:bull_exchange/src/dca/presentation/dca_flow.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_test/flutter_test.dart';

import '../dca_fixtures.dart';

final _states = <String, DcaFlowState>{
  'loading': dcaLoadingState,
  'setup': dcaSetupState,
  'payout': dcaPayoutState,
  'review': dcaReviewState,
  'confirming': dcaConfirmingState,
  'done': dcaDoneState,
  'sessionEnded': const DcaSessionEnded(),
  'closed': const DcaClosed(),
};

final _events = <String, DcaFlowEvent>{
  'contextLoaded': DcaContextLoaded(1, ReadGot(dcaContext)),
  'retry': const DcaRetryPressed(),
  'amount': const DcaAmountChanged(AmountTyped('5')),
  'frequency': const DcaFrequencyPicked(DcaBuyFrequency.hourly),
  'continue': const DcaContinuePressed(),
  'fundingReturned': const DcaFundingReturned(),
  'kycReturned': const DcaKycReturned(),
  'detourLoaded': DcaDetourLoaded(ReadGot(dcaContext)),
  'payout': const DcaPayoutChosen(dcaPayout),
  'walletChosen': const DcaWalletChosen(dcaBitcoinWallet),
  'addressRead': const DcaWalletAddressRead(dcaBitcoinWallet, 'bc1qdefault'),
  'confirmPressed': const DcaConfirmPressed(),
  'confirm': DcaConfirmChanged(
    ConfirmAnswered(1, GateAdmitted(WriteDone(dcaPlan))),
  ),
  'back': const DcaBackPressed(),
  'donePressed': const DcaDonePressed(),
  'session': const DcaSessionChanged(buyOtherSession),
};

const _moves = <(String, String), Type>{
  ('loading', 'contextLoaded'): DcaSetup,
  ('loading', 'back'): DcaClosed,
  ('loading', 'donePressed'): DcaClosed,
  ('loading', 'session'): DcaSessionEnded,
  ('setup', 'amount'): DcaSetup,
  ('setup', 'frequency'): DcaSetup,
  ('setup', 'continue'): DcaSetup,
  ('setup', 'back'): DcaClosed,
  ('setup', 'session'): DcaSessionEnded,
  ('payout', 'payout'): DcaReview,
  ('payout', 'walletChosen'): DcaPayoutPick,
  ('payout', 'back'): DcaSetup,
  ('payout', 'session'): DcaSessionEnded,
  ('review', 'confirmPressed'): DcaConfirming,
  ('review', 'back'): DcaPayoutPick,
  ('review', 'session'): DcaSessionEnded,
  ('confirming', 'confirm'): DcaDone,
  ('confirming', 'session'): DcaSessionEnded,
  ('done', 'back'): DcaClosed,
  ('done', 'donePressed'): DcaClosed,
  ('done', 'session'): DcaSessionEnded,
  ('sessionEnded', 'back'): DcaClosed,
  ('sessionEnded', 'donePressed'): DcaClosed,
};

void main() {
  test('the sample states are the ones they name', () {
    expect(dcaLoadingState, isA<DcaLoading>());
    expect(
      (dcaSetupState as DcaSetup).amount,
      isA<AmountEditing>().having((s) => s.quote, 'quote', isA<RateReady>()),
    );
    expect(dcaPayoutState, isA<DcaPayoutPick>());
    expect(dcaReviewState, isA<DcaReview>());
    expect(dcaConfirmingState, isA<DcaConfirming>());
    expect(dcaDoneState, isA<DcaDone>());
  });

  group('every (state, event) pair', () {
    for (final MapEntry(key: stateName, value: state) in _states.entries) {
      for (final MapEntry(key: eventName, value: event) in _events.entries) {
        final expected = _moves[(stateName, eventName)];
        test('$stateName + $eventName', () {
          final next = transitionDcaFlow(state, event);
          if (expected == null) {
            expect(identical(next.state, state), isTrue, reason: '$next');
            expect(next.effects, isEmpty);
          } else {
            expect(next.state.runtimeType, expected);
            expect(identical(next.state, state), isFalse);
          }
        });
      }
    }
  });

  test('every state is reachable', () {
    final reached = <Type>{dcaFlowStart(buySession).state.runtimeType};
    for (final state in _states.values) {
      reached.add(state.runtimeType);
      for (final event in _events.values) {
        reached.add(transitionDcaFlow(state, event).state.runtimeType);
      }
    }
    expect(reached, {
      DcaLoading,
      DcaSetup,
      DcaPayoutPick,
      DcaReview,
      DcaConfirming,
      DcaDone,
      DcaSessionEnded,
      DcaClosed,
    });
  });

  test('no session has ended; a session loads the account', () {
    expect(dcaFlowStart(null).state, isA<DcaSessionEnded>());
    expect(dcaFlowStart(buySession).effects, [const DcaLoadContext(1)]);
  });

  test('a failed load has a Retry that loads again', () {
    final failed = transitionDcaFlow(
      dcaLoadingState,
      const DcaContextLoaded(1, ReadUnreachable('down', isNetwork: true)),
    ).state;
    expect((failed as DcaLoading).load, isA<ContextFailed<DcaContext>>());
    expect(transitionDcaFlow(failed, const DcaRetryPressed()).effects, [
      const DcaLoadContext(2),
    ]);
  });

  test('Continue without touching the frequency buys daily', () {
    final next = applyDca(dcaSetupState, const [
      DcaAmountChanged(AmountTyped('10')),
      DcaContinuePressed(),
    ]).state;
    expect(
      next,
      isA<DcaPayoutPick>().having(
        (s) => s.frequency,
        'frequency',
        DcaBuyFrequency.daily,
      ),
    );
  });

  test('an amount over the balance is the funding detour, back to the '
      'same draft', () {
    final detour = applyDca(dcaSetupState, const [
      DcaAmountChanged(AmountTyped('500')),
      DcaFrequencyPicked(DcaBuyFrequency.hourly),
      DcaContinuePressed(),
    ]).state;
    expect((detour as DcaSetup).amount, isA<AmountFundingDetour>());
    final reload = transitionDcaFlow(detour, const DcaFundingReturned());
    expect(reload.effects, [const DcaReloadForDetour()]);
    final rich = dcaContextWith(
      summary: buySummaryWith(
        balances: const [UserBalance(amount: 1000, currencyCode: 'CAD')],
      ),
    );
    final back = transitionDcaFlow(
      reload.state,
      DcaDetourLoaded(ReadGot(rich)),
    ).state;
    expect(
      (back as DcaSetup).amount,
      isA<AmountEditing>().having((s) => s.draft.text, 'text', '500'),
    );
    expect(back.frequency, DcaBuyFrequency.hourly);
  });

  test('a KYC level too low is the KYC detour; it returns to the draft', () {
    final low = dcaContextWith(summary: buySummaryWith(groups: const []));
    final detour = applyDca(dcaLoadingState, [
      DcaContextLoaded(1, ReadGot(low)),
      const DcaAmountChanged(
        AmountRateArrived(ExchangeCatalog.cad, ReadGot(50000.0)),
      ),
      const DcaAmountChanged(AmountTyped('10')),
      const DcaFrequencyPicked(DcaBuyFrequency.hourly),
      const DcaContinuePressed(),
    ]).state;
    expect((detour as DcaSetup).amount, isA<AmountKycDetour>());
    final reload = transitionDcaFlow(detour, const DcaKycReturned());
    expect(reload.effects, [const DcaReloadForDetour()]);
    final back = transitionDcaFlow(
      reload.state,
      DcaDetourLoaded(ReadGot(dcaContext)),
    ).state;
    expect(
      (back as DcaSetup).amount,
      isA<AmountEditing>().having((s) => s.draft.text, 'text', '10'),
    );
    expect(back.frequency, DcaBuyFrequency.hourly);
  });

  test('no funded balance has no market; funding reloads', () {
    final empty = dcaContextWith(summary: buySummaryWith(balances: const []));
    final setup = transitionDcaFlow(
      dcaLoadingState,
      DcaContextLoaded(1, ReadGot(empty)),
    ).state;
    expect((setup as DcaSetup).amount, isA<AmountNoMarket>());
    expect(transitionDcaFlow(setup, const DcaFundingReturned()).effects, [
      const DcaReloadForDetour(),
    ]);
  });

  group('an app wallet', () {
    final asked = transitionDcaFlow(
      dcaPayoutState,
      const DcaWalletChosen(dcaLiquidWallet),
    );

    test('has its address read, then is reviewed with it', () {
      expect(asked.effects, [const DcaReadWalletAddress(dcaLiquidWallet)]);
      final review = transitionDcaFlow(
        asked.state,
        const DcaWalletAddressRead(dcaLiquidWallet, 'lq1fresh'),
      ).state;
      expect(
        (review as DcaReview).plan.payout,
        const DcaPayout(BtcNetwork.liquid, 'lq1fresh', wallet: dcaLiquidWallet),
      );
    });

    test('is the only one answered: another address or payout is dropped', () {
      for (final event in const <DcaFlowEvent>[
        DcaWalletAddressRead(dcaBitcoinWallet, 'bc1qother'),
        DcaWalletChosen(dcaBitcoinWallet),
        DcaPayoutChosen(DcaPayout(BtcNetwork.lightning, 'me@example.com')),
      ]) {
        final next = transitionDcaFlow(asked.state, event);
        expect(identical(next.state, asked.state), isTrue);
        expect(next.effects, isEmpty);
      }
    });

    test('without an address stays on the pick and says so', () {
      final failed = transitionDcaFlow(
        asked.state,
        const DcaWalletAddressRead(dcaLiquidWallet, null),
      ).state;
      expect(
        failed,
        isA<DcaPayoutPick>()
            .having((s) => s.addressUnavailable, 'unavailable', isTrue)
            .having((s) => s.resolving, 'resolving', isNull),
      );
    });

    test('answered after Back does not open the review', () {
      final back = transitionDcaFlow(asked.state, const DcaBackPressed()).state;
      final late = transitionDcaFlow(
        back,
        const DcaWalletAddressRead(dcaLiquidWallet, 'lq1fresh'),
      ).state;
      expect(identical(late, back), isTrue);
    });
  });

  test('Back from the payout keeps the draft and the frequency', () {
    final back =
        transitionDcaFlow(dcaPayoutState, const DcaBackPressed()).state
            as DcaSetup;
    expect(back.frequency, DcaBuyFrequency.weekly);
    expect(
      back.amount,
      isA<AmountEditing>().having((s) => s.draft.text, 'text', '10'),
    );
  });

  test('Confirm sends the create once; pressed again it is a stay', () {
    expect(
      transitionDcaFlow(dcaReviewState, const DcaConfirmPressed()).effects,
      [DcaConfirmEffect(ConfirmSend(dcaPlan, 1))],
    );
    for (final event in const [DcaConfirmPressed(), DcaRetryPressed()]) {
      expect(
        identical(
          transitionDcaFlow(dcaConfirmingState, event).state,
          dcaConfirmingState,
        ),
        isTrue,
      );
    }
  });

  test('an unknown create re-reads the account, never creates again', () {
    final verifying = applyDca(dcaConfirmingState, const [
      DcaConfirmChanged(
        ConfirmAnswered(1, GateAdmitted(WriteOutcomeUnknown('lost'))),
      ),
    ]);
    expect(verifying.effects, [DcaConfirmEffect(ConfirmVerify(dcaPlan, 1))]);
    final unverified = transitionDcaFlow(
      verifying.state,
      const DcaConfirmChanged(
        ConfirmVerified(1, ConfirmCheckFailed(ReadProblemMalformed())),
      ),
    ).state;
    expect(
      identical(
        transitionDcaFlow(unverified, const DcaConfirmPressed()).state,
        unverified,
      ),
      isTrue,
    );
    expect(
      transitionDcaFlow(unverified, const DcaBackPressed()).state,
      const DcaClosed(),
    );
  });

  test('the re-read: active at the plan address is applied', () {
    final active = buySummaryWith().copyWith(
      dca: const UserDca(isActive: true, address: 'bc1qdefault'),
    );
    expect(
      dcaConfirmCheck(dcaPlan, ReadGot(active)),
      isA<ConfirmSeenApplied<DcaPlan>>(),
    );
    expect(
      dcaConfirmCheck(dcaPlan, ReadGot(buySummaryWith())),
      isA<ConfirmSeenNotApplied<DcaPlan>>(),
    );
  });

  test('done turns the DCA preference on', () {
    expect(
      transitionDcaFlow(
        dcaConfirmingState,
        DcaConfirmChanged(ConfirmAnswered(1, GateAdmitted(WriteDone(dcaPlan)))),
      ).effects,
      [const DcaActivated()],
    );
  });

  test('a refused create goes back to the review on Back', () {
    final failed = applyDca(dcaConfirmingState, const [
      DcaConfirmChanged(
        ConfirmAnswered(1, GateAdmitted(WriteRefused(ExchangeRefusal()))),
      ),
    ]).state;
    expect(
      transitionDcaFlow(failed, const DcaBackPressed()).state,
      isA<DcaReview>(),
    );
  });
}
