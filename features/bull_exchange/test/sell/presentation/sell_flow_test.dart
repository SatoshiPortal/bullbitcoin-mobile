import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:fees/fees.dart';
import 'package:bull_exchange/src/payin/payin_runner.dart';
import 'package:bull_exchange/src/payin/app_wallet_funds.dart';
import 'package:bull_exchange/src/payin/app_wallet.dart';
import 'package:bull_exchange/src/payin/payin_funds.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_test/flutter_test.dart';

import '../sell_fixtures.dart';

final _states = <String, SellFlowState>{
  'loading': sellLoadingState,
  'amount': sellAmountState,
  'payout': sellPayoutState,
  'recipient': sellRecipientState,
  'requirements': sellRequirementsState,
  'ordering': sellOrderingState,
  'review': sellReviewState,
  'paying': sellPayingState,
  'done': sellDoneState,
  'sessionEnded': const SellSessionEnded(),
  'closed': const SellClosed(),
};

final _events = <String, SellFlowEvent>{
  'contextLoaded': SellContextLoaded(1, ReadGot(sellContext)),
  'retry': const SellRetryPressed(),
  'amount': const SellAmountChanged(AmountTyped('5')),
  'kycReturned': const SellKycReturned(),
  'detourLoaded': SellDetourLoaded(ReadGot(sellContext)),
  'source': const SellSourcePicked(sellAppWallet),
  'external': const SellSourcePicked(PayinFromExternal(BtcNetwork.liquid)),
  'max': const SellMaxPressed(),
  'maxRead': const SellMaxRead(
    sellAppWallet,
    AmountDraft(market: ExchangeCatalog.cad),
    150000,
  ),
  'payout': const SellPayoutPicked(SellPayoutChoice.balance),
  'picked': SellRecipientPicked(sellBankRecipient),
  'requirements': const SellRequirementsChanged(
    RequirementInteracEvent(InteracQuestionTyped('Colour?')),
  ),
  'order': SellOrderChanged(
    OrderCreateAnswered(1, GateAdmitted(WriteDone<Order>(sellOrder()))),
  ),
  'confirm': SellConfirmPressed(sellNow),
  'spendFees': const SellSpendChanged(SpendFeesLoaded(1, sellFees)),
  'spendRbf': const SellSpendChanged(SpendRbfChanged(enabled: false)),
  'payin': SellPayinChanged(
    PayinBuildAnswered<PayinSpend>(
      1,
      const PayinBuildFailed(PayinBuildProblem.insufficientFunds),
      sellNow,
    ),
  ),
  'back': const SellBackPressed(),
  'donePressed': const SellDonePressed(),
  'visibility': const SellVisibilityChanged(visible: false),
  'session': const SellSessionChanged(sellOtherSession),
};

/// Every (state, event) pair that is not a stay, and the state it leads to.
const _moves = <(String, String), Type>{
  ('loading', 'contextLoaded'): SellAmount,
  ('loading', 'back'): SellClosed,
  ('loading', 'donePressed'): SellClosed,
  ('loading', 'session'): SellSessionEnded,
  ('amount', 'amount'): SellAmount,
  ('amount', 'back'): SellClosed,
  ('amount', 'session'): SellSessionEnded,
  // Picking the preselected wallet keeps it whatever the amount.
  ('amount', 'source'): SellAmount,
  ('amount', 'external'): SellAmount,
  ('amount', 'max'): SellAmount,
  ('amount', 'maxRead'): SellAmount,
  ('payout', 'payout'): SellOrdering,
  ('payout', 'back'): SellAmount,
  ('payout', 'session'): SellSessionEnded,
  ('recipient', 'picked'): SellOrdering,
  ('recipient', 'back'): SellPayoutPick,
  ('recipient', 'session'): SellSessionEnded,
  ('requirements', 'requirements'): SellRequirements,
  ('requirements', 'back'): SellRecipient,
  ('requirements', 'session'): SellSessionEnded,
  ('ordering', 'order'): SellOrdering,
  ('ordering', 'spendFees'): SellOrdering,
  ('ordering', 'session'): SellSessionEnded,
  ('review', 'confirm'): SellPaying,
  ('review', 'spendRbf'): SellOrdering,
  ('review', 'back'): SellPayoutPick,
  ('review', 'session'): SellSessionEnded,
  ('paying', 'payin'): SellPaying,
  ('paying', 'back'): SellOrdering,
  ('paying', 'session'): SellSessionEnded,
  ('done', 'back'): SellClosed,
  ('done', 'donePressed'): SellClosed,
  ('done', 'session'): SellSessionEnded,
  ('sessionEnded', 'back'): SellClosed,
  ('sessionEnded', 'donePressed'): SellClosed,
};

SellPaying _paying(SellPayinState payin) {
  final paying = sellPayingState as SellPaying;
  return SellPaying(
    paying.open,
    paying.request,
    paying.quoted,
    payin,
    paying.spend,
  );
}

void main() {
  test('the sample states are the ones they name', () {
    expect(sellAmountState, isA<SellAmount>());
    expect(
      (sellAmountState as SellAmount).amount,
      isA<AmountEditing>().having((s) => s.quote, 'quote', isA<RateReady>()),
    );
    expect((sellAmountState as SellAmount).source, sellAppWallet);
    expect(sellPayoutState, isA<SellPayoutPick>());
    expect(sellRecipientState, isA<SellRecipient>());
    expect(sellRequirementsState, isA<SellRequirements>());
    expect(
      (sellOrderingState as SellOrdering).order,
      isA<OrderCreating<SellRequest, Order>>(),
    );
    expect(
      (sellReviewState as SellOrdering).order,
      isA<OrderQuoted<SellRequest, Order>>(),
    );
    expect(
      (sellPayingState as SellPaying).payin,
      isA<PayinBuilding<PayinSpend>>(),
    );
  });

  group('every (state, event) pair', () {
    for (final MapEntry(key: stateName, value: state) in _states.entries) {
      for (final MapEntry(key: eventName, value: event) in _events.entries) {
        final expected = _moves[(stateName, eventName)];
        test('$stateName + $eventName', () {
          final next = transitionSellFlow(state, event);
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
    final reached = <Type>{sellFlowStart(sellSession).state.runtimeType};
    for (final state in _states.values) {
      reached.add(state.runtimeType);
      for (final event in _events.values) {
        reached.add(transitionSellFlow(state, event).state.runtimeType);
      }
    }
    expect(reached, {
      SellLoading,
      SellAmount,
      SellPayoutPick,
      SellRecipient,
      SellRequirements,
      SellOrdering,
      SellPaying,
      SellDone,
      SellSessionEnded,
      SellClosed,
    });
  });

  group('order and quote', () {
    test('a created order is quoted with its lock timer', () {
      final next = transitionSellFlow(sellOrderingState, _events['order']!);
      expect(next.effects, [
        const SellOrderEffect(OrderStartLockTimer<SellRequest>('s-1')),
      ]);
    });

    test('an unknown create re-reads; it never sends again', () {
      final next = transitionSellFlow(
        sellOrderingState,
        const SellOrderChanged(
          OrderCreateAnswered(1, GateAdmitted(WriteOutcomeUnknown('lost'))),
        ),
      );
      expect(
        (next.state as SellOrdering).order,
        isA<OrderVerifying<SellRequest, Order>>(),
      );
      expect(next.effects.single, isA<SellOrderEffect>());
      final again = transitionSellFlow(next.state, const SellRetryPressed());
      expect(identical(again.state, next.state), isTrue);
    });

    test('Confirm stops the quote timers and builds the payin', () {
      final next = transitionSellFlow(
        sellReviewState,
        SellConfirmPressed(sellNow),
      );
      expect(
        next.effects.first,
        const SellOrderEffect(OrderStopTimers<SellRequest>('s-1')),
      );
      final build =
          (next.effects.last as SellPayinEffect).effect
              as PayinBuild<PayinSpend>;
      expect(build.order.orderId, 's-1');
      expect(build.target, const OnchainDeposit('bc1qdeposit'));
      expect(build.spend, const PayinWalletSpend('w-1', sellDefaultOptions));
      expect(build.attempt, 1);
      expect(next.effects, hasLength(2));
    });

    test('Confirm on a refreshing quote does nothing', () {
      final review = sellReviewState as SellOrdering;
      final refreshing = SellOrdering(
        review.open,
        review.request,
        OrderQuoted(
          QuotedOrder('s-1', sellOrder() as Order),
          const QuoteRefreshing(0),
        ),
        review.spend,
      );
      final next = transitionSellFlow(refreshing, SellConfirmPressed(sellNow));
      expect(identical(next.state, refreshing), isTrue);
    });

    test('a payout to a recipient creates a payment order with its params', () {
      final ordering = sellOrderingFromRecipient as SellOrdering;
      expect(ordering.request.payout, isA<SellToRecipient>());
      expect(ordering.request.sent.type, OrderType.fiatPayment);
      expect(ordering.request.sent.recipientId, 'r-bank');
    });

    test('a recipient the filter refuses stays with the refusal', () {
      final next = transitionSellFlow(
        sellRecipientState,
        SellRecipientPicked(sellThirdPartyRecipient),
      );
      expect((next.state as SellRecipient).refused, sellThirdPartyRecipient);
    });
  });

  group('spend options', () {
    test('a new order reads the fee estimates beside the create', () {
      final next = transitionSellFlow(
        sellPayoutState,
        const SellPayoutPicked(SellPayoutChoice.balance),
      );
      expect(
        (next.state as SellOrdering).spend,
        const SpendFeesLoading('w-1', 1),
      );
      expect(next.effects, contains(const SellSpendEffect(SpendLoadFees(1))));
    });

    test('the quote points the previews at its deposit and amount', () {
      final review = sellReviewState as SellOrdering;
      expect(
        (review.spend as SpendOptionsReady).target,
        const SpendPreviewTarget('bc1qdeposit', 20000),
      );
    });

    test('Confirm waits while the fee estimates load or failed', () {
      final review = sellReviewState as SellOrdering;
      for (final spend in const [
        SpendFeesLoading('w-1', 1),
        SpendFeesUnavailable('w-1', 1),
      ]) {
        final waiting = SellOrdering(
          review.open,
          review.request,
          review.order,
          spend,
        );
        final next = transitionSellFlow(waiting, SellConfirmPressed(sellNow));
        expect(identical(next.state, waiting), isTrue);
        expect(next.effects, isEmpty);
      }
    });

    test('the options chosen on the review build the payin', () {
      final changed = applySell(sellReviewState, const [
        SellSpendChanged(SpendFeePicked(FeeSelection.economic)),
        SellSpendChanged(SpendRbfChanged(enabled: false)),
        SellSpendChanged(SpendPayjoinChanged(enabled: false)),
      ]);
      final next = transitionSellFlow(changed, SellConfirmPressed(sellNow));
      final build =
          (next.state as SellPaying).payin as PayinBuilding<PayinSpend>;
      expect(
        build.spend.options,
        const PayinSpendOptions(
          fee: PayinFeeRate(1250),
          replaceByFee: false,
          coins: {},
          payjoin: false,
        ),
      );
    });

    test('once the payin started, options can no longer change', () {
      final next = transitionSellFlow(
        sellPayingState,
        const SellSpendChanged(SpendFeePicked(FeeSelection.slow)),
      );
      expect(identical(next.state, sellPayingState), isTrue);
    });

    test('Back before anything was sent keeps the chosen options', () {
      final changed = applySell(sellReviewState, [
        const SellSpendChanged(SpendFeePicked(FeeSelection.slow)),
        SellConfirmPressed(sellNow),
      ]);
      expect(changed, isA<SellPaying>());
      final back = transitionSellFlow(changed, const SellBackPressed()).state;
      expect(
        ((back as SellOrdering).spend as SpendOptionsReady).selection,
        FeeSelection.slow,
      );
    });
  });

  group('payin', () {
    test('a lapsed quote before the send refreshes; Confirm waits', () {
      final next = transitionSellFlow(
        sellReviewState,
        SellConfirmPressed(sellNow.add(const Duration(hours: 2))),
      );
      expect(
        (next.state as SellOrdering).order,
        isA<OrderQuoted<SellRequest, Order>>().having(
          (o) => o.status,
          'status',
          const QuoteRefreshing(0),
        ),
      );
      expect(
        next.effects.last,
        const SellOrderEffect(OrderRefresh<SellRequest>('s-1')),
      );
    });

    test('the payin seen by the exchange (under review included) is done', () {
      final watching = _paying(
        PayinWatching<PayinSpend>(
          sellOrder(),
          const OnchainDeposit('bc1qdeposit'),
          'tx-1',
          WatchWatching<Order>(sellOrder(), 0, 0, 1),
        ),
      );
      final next = transitionSellFlow(
        watching,
        SellPayinChanged(
          PayinWatchEvent(
            WatchPolled(
              's-1',
              1,
              ReadGot<Order>(
                sellOrder(payinStatus: OrderPayinStatus.underReview),
              ),
            ),
          ),
        ),
      );
      expect(next.state, isA<SellDone>());
    });

    test('Back from a payin the exchange refused leaves, never resends', () {
      final refused = _paying(
        PayinRefusedByExchange<PayinSpend>(sellOrder(), 'tx-1'),
      );
      expect(
        transitionSellFlow(refused, const SellBackPressed()).state,
        isA<SellClosed>(),
      );
      expect(
        identical(
          transitionSellFlow(refused, const SellRetryPressed()).state,
          refused,
        ),
        isTrue,
      );
    });

    test('a session change stops the payin watch', () {
      final next = transitionSellFlow(sellPayingState, _events['session']!);
      expect(next.state, isA<SellSessionEnded>());
      expect(next.effects, [
        const SellPayinEffect(PayinWatchEffect(WatchStop('s-1'))),
      ]);
    });
  });

  test('an order limit refusal goes back to the amount with the limit', () {
    final back = applySell(sellOrderingState, [
      SellOrderChanged(
        OrderCreateAnswered(
          1,
          GateAdmitted(
            WriteRefused(
              ExchangeRefusal(
                orderLimit: const ExchangeOrderLimit(
                  ExchangeOrderAmountBound.minimum,
                  20,
                  'CAD',
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
    expect(back, isA<SellAmount>());
    final amount = (back as SellAmount).amount as AmountEditing;
    expect(amount.draft.text, '10');
    expect(amount.problem, const AmountBelowMinimum(20));
    final again = applySell(back, const [
      SellAmountChanged(AmountContinuePressed()),
    ]);
    expect(
      ((again as SellAmount).amount as AmountEditing).problem,
      const AmountBelowMinimum(20),
    );
    // Within the limit, Continue reads the wallet's funds before going on.
    expect(
      applySell(again, const [
        SellAmountChanged(AmountTyped('25')),
        SellAmountChanged(AmountContinuePressed()),
      ]),
      isA<SellAmount>().having(
        (state) => state.funds,
        'funds',
        isA<PayinFundsChecking>(),
      ),
    );
  });

  test('the fiat balance never limits a sale', () {
    for (final state in [sellAmountState, sellFundedAmountState]) {
      expect(
        applySell(state, const [
          SellAmountChanged(AmountTyped('980')),
          SellAmountChanged(AmountContinuePressed()),
        ]),
        isA<SellAmount>().having(
          (state) => state.funds,
          'funds',
          isA<PayinFundsChecking>(),
        ),
      );
    }
  });

  group('the source beside the amount', () {
    SellFlowState opened(List<AppWallet> wallets) =>
        applySell(sellLoadingState, [
          SellContextLoaded(
            1,
            ReadGot(SellContext(sellSummary, wallets: wallets)),
          ),
        ]);

    test('the one Liquid setup wallet is preselected', () {
      const liquid = AppWallet(
        walletId: 'l-1',
        rail: BtcNetwork.liquid,
        isDefault: true,
      );
      expect(
        (opened(const [sellWallet, liquid]) as SellAmount).source,
        liquid.source,
      );
    });

    test('a wallet gone after the KYC detour gives way to a listed one', () {
      const other = AppWallet(walletId: 'w-2', rail: BtcNetwork.bitcoin);
      const draft = AmountDraft(market: ExchangeCatalog.cad, text: '100');
      const quote = RateReady(MarketRate(ExchangeCatalog.cad, 50000));
      final detour = SellAmount(
        SellOpen(sellSession, sellContext),
        const AmountKycDetour(draft, quote),
        sellAppWallet,
      );
      final back = applySell(detour, [
        SellDetourLoaded(
          ReadGot(SellContext(sellSummary, wallets: const [other])),
        ),
      ]);
      expect((back as SellAmount).source, other.source);
    });

    test('without a wallet nothing is preselected and Continue waits', () {
      final amount = applySell(opened(const []), const [
        SellAmountChanged(
          AmountRateArrived(ExchangeCatalog.cad, ReadGot(50000.0)),
        ),
        SellAmountChanged(AmountTyped('10')),
      ]);
      expect((amount as SellAmount).source, isNull);
      final next = transitionSellFlow(
        amount,
        const SellAmountChanged(AmountContinuePressed()),
      );
      expect(identical(next.state, amount), isTrue);
      final picked = applySell(amount, const [
        SellSourcePicked(PayinFromExternal(BtcNetwork.bitcoin)),
        SellAmountChanged(AmountTyped('10')),
        SellAmountChanged(AmountContinuePressed()),
      ]);
      expect(
        (picked as SellPayoutPick).source,
        const PayinFromExternal(BtcNetwork.bitcoin),
      );
    });

    group('follows the amount', () {
      const liquid = AppWallet(
        walletId: 'l-1',
        rail: BtcNetwork.liquid,
        isDefault: true,
        balanceSats: 30000,
      );
      const bitcoin = AppWallet(
        walletId: 'b-1',
        rail: BtcNetwork.bitcoin,
        isDefault: true,
        balanceSats: 500000,
      );
      // 10 CAD is 20 000 sats at 50 000 CAD/BTC.
      final start = applySell(opened(const [bitcoin, liquid]), const [
        SellAmountChanged(
          AmountRateArrived(ExchangeCatalog.cad, ReadGot(50000.0)),
        ),
      ]);
      PayinSource? sourceOf(SellFlowState state) =>
          (state as SellAmount).source;
      SellFlowState typed(SellFlowState state, String text) =>
          applySell(state, [SellAmountChanged(AmountTyped(text))]);

      test('Liquid while it covers, else Bitcoin, and back', () {
        expect(sourceOf(start), liquid.source);
        expect(sourceOf(typed(start, '10')), liquid.source);
        final over = typed(start, '100');
        expect(sourceOf(over), bitcoin.source);
        expect(sourceOf(typed(over, '10')), liquid.source);
      });

      test('an amount no wallet covers keeps the source', () {
        expect(sourceOf(typed(start, '1000')), liquid.source);
        expect(sourceOf(typed(typed(start, '100'), '1000')), bitcoin.source);
      });

      test('a wallet the user picked stays, the preselected one too', () {
        for (final wallet in const [bitcoin, liquid]) {
          final picked = applySell(start, [SellSourcePicked(wallet.source)]);
          expect(sourceOf(typed(picked, '10')), wallet.source);
          expect(sourceOf(typed(picked, '100')), wallet.source);
        }
        const external = PayinFromExternal(BtcNetwork.bitcoin);
        final outside = applySell(start, const [SellSourcePicked(external)]);
        expect(sourceOf(typed(outside, '10')), external);
      });

      test('it stays after going on and Back', () {
        final checking = applySell(typed(start, '10'), [
          SellSourcePicked(bitcoin.source),
          const SellAmountChanged(AmountContinuePressed()),
        ]) as SellAmount;
        final back = applySell(checking, [
          SellFundsRead(
            bitcoin.source,
            (checking.funds as PayinFundsChecking).amount,
            const AppWalletBalance(balanceSats: 500000, maxSats: 490000),
          ),
          const SellBackPressed(),
        ]);
        expect(sourceOf(typed(back, '5')), bitcoin.source);
      });

      test('Max keeps the wallet it was read for', () {
        final onBitcoin = typed(start, '100') as SellAmount;
        final draft = (onBitcoin.amount as AmountEditing).draft;
        final maxed = applySell(onBitcoin, [
          const SellMaxPressed(),
          SellMaxRead(bitcoin.source, draft, 20000),
        ]);
        expect(sourceOf(maxed), bitcoin.source);
      });
    });

    AmountDraft draftOf(SellFlowState state) =>
        ((state as SellAmount).amount as AmountEditing).draft;

    /// Max pressed on [state], answered with [sats] for the draft it was
    /// pressed on.
    SellFlowState maxed(SellFlowState state, int? sats) => applySell(state, [
      const SellMaxPressed(),
      SellMaxRead(sellAppWallet, draftOf(state), sats),
    ]);

    test('Max reads the wallet, then enters its max in fiat', () {
      final pressed = transitionSellFlow(
        sellAmountState,
        const SellMaxPressed(),
      );
      expect(pressed.effects, [
        SellReadMax(sellAppWallet, draftOf(sellAmountState)),
      ]);
      // 150 001 sats at 50 000 CAD/BTC is 75.0005 CAD: rounded down.
      final read = maxed(sellAmountState, 150001);
      final draft = draftOf(read);
      expect(draft.unit, AmountUnit.fiat);
      expect(draft.text, '75.00');
      expect((read as SellAmount).maxUnavailable, isFalse);
    });

    test('in bitcoin, Max enters the bitcoin itself', () {
      final bitcoin = applySell(sellAmountState, const [
        SellAmountChanged(AmountUnitToggled()),
      ]);
      final draft = draftOf(maxed(bitcoin, 150000));
      expect(draft.unit, AmountUnit.bitcoin);
      expect(draft.text, '0.0015');
    });

    test('an unreadable max says so; a stale answer is dropped', () {
      final failed = maxed(sellAmountState, null);
      expect((failed as SellAmount).maxUnavailable, isTrue);
      final stale = transitionSellFlow(
        sellAmountState,
        SellMaxRead(
          const PayinFromAppWallet('w-2', BtcNetwork.liquid),
          draftOf(sellAmountState),
          1,
        ),
      );
      expect(identical(stale.state, sellAmountState), isTrue);
    });

    test('a late Max never replaces what was typed since', () {
      final pressedOn = draftOf(sellAmountState);
      for (final since in const <SellFlowEvent>[
        SellAmountChanged(AmountTyped('12')),
        SellAmountChanged(AmountUnitToggled()),
        SellAmountChanged(AmountMarketChosen(ExchangeCatalog.eur)),
      ]) {
        final edited = applySell(sellAmountState, [
          const SellMaxPressed(),
          since,
        ]);
        for (final sats in const [150000, null]) {
          final late = transitionSellFlow(
            edited,
            SellMaxRead(sellAppWallet, pressedOn, sats),
          );
          expect(identical(late.state, edited), isTrue, reason: '$since');
        }
      }
    });

    test('an outside wallet has no Max to read', () {
      final external = applySell(sellAmountState, const [
        SellSourcePicked(PayinFromExternal(BtcNetwork.liquid)),
      ]);
      final next = transitionSellFlow(external, const SellMaxPressed());
      expect(identical(next.state, external), isTrue);
      expect(next.effects, isEmpty);
    });

    test('another source keeps the amount typed', () {
      final typed = applySell(sellAmountState, const [
        SellAmountChanged(AmountTyped('50')),
      ]);
      final picked = applySell(typed, const [
        SellSourcePicked(PayinFromExternal(BtcNetwork.liquid)),
      ]);
      expect(((picked as SellAmount).amount as AmountEditing).draft.text, '50');
      expect(picked.source, const PayinFromExternal(BtcNetwork.liquid));
    });

    group('Continue checks the app wallet can pay', () {
      final amount = sellCheckedAmount;

      test('it reads the wallet, then goes on when it can', () {
        final checking = sellCheckingFundsState as SellAmount;
        expect(checking.funds, PayinFundsChecking(amount));
        expect(
          transitionSellFlow(
            sellAmountState,
            const SellAmountChanged(AmountTyped('10')),
          ).effects,
          isNot(contains(isA<SellCheckFunds>())),
        );
        expect(
          transitionSellFlow(
            applySell(sellAmountState, const [
              SellAmountChanged(AmountTyped('10')),
            ]),
            const SellAmountChanged(AmountContinuePressed()),
          ).effects,
          [SellCheckFunds(sellAppWallet, amount)],
        );
        expect(
          applySell(checking, [
            SellFundsRead(
              sellAppWallet,
              amount,
              AppWalletBalance(
                balanceSats: amount.sats + 5000,
                maxSats: amount.sats + 1000,
              ),
            ),
          ]),
          isA<SellPayoutPick>(),
        );
      });

      test('more than the wallet holds stays, saying what Max sells', () {
        final short = applySell(sellCheckingFundsState, [
          SellFundsRead(
            sellAppWallet,
            amount,
            AppWalletBalance(
              balanceSats: amount.sats - 1,
              maxSats: amount.sats - 900,
            ),
          ),
        ]);
        expect((short as SellAmount).funds, PayinFundsShort(amount.sats - 900));
        expect((short.amount as AmountEditing).draft.text, '10');
        // No max to name, never "up to 0": the reserve takes everything, or
        // the fee rate is unknown.
        for (final funds in [
          const AppWalletBalance(balanceSats: 300, maxSats: null),
          const AppWalletBalance(balanceSats: 300, maxSats: 0),
          AppWalletBalance(balanceSats: amount.sats - 1, maxSats: null),
        ]) {
          final noMax = applySell(sellCheckingFundsState, [
            SellFundsRead(sellAppWallet, amount, funds),
          ]);
          expect((noMax as SellAmount).funds, const PayinFundsShort(null));
        }
        // An edit clears it.
        final edited = applySell(short, const [
          SellAmountChanged(AmountTyped('5')),
        ]);
        expect((edited as SellAmount).funds, const PayinFundsNotChecked());
      });

      test('within the balance but above Max goes on', () {
        // Max leans high (every coin an input, the fastest fee): the payin
        // finds out with the fee picked on the review.
        expect(
          applySell(sellCheckingFundsState, [
            SellFundsRead(
              sellAppWallet,
              amount,
              AppWalletBalance(
                balanceSats: amount.sats + 1,
                maxSats: amount.sats - 1,
              ),
            ),
          ]),
          isA<SellPayoutPick>(),
        );
        // The whole balance leaves nothing for a fee, at any rate.
        expect(
          applySell(sellCheckingFundsState, [
            SellFundsRead(
              sellAppWallet,
              amount,
              AppWalletBalance(
                balanceSats: amount.sats,
                maxSats: amount.sats - 1,
              ),
            ),
          ]),
          isA<SellAmount>(),
        );
      });

      test('a wallet that cannot be read does not hold the sale up', () {
        expect(
          applySell(sellCheckingFundsState, [
            SellFundsRead(sellAppWallet, amount, const AppWalletUnreadable()),
          ]),
          isA<SellPayoutPick>(),
        );
      });

      test('a late answer lands only on the Continue it was read for', () {
        final edited = applySell(sellCheckingFundsState, const [
          SellAmountChanged(AmountTyped('5')),
        ]);
        expect(
          applySell(edited, [
            SellFundsRead(
              sellAppWallet,
              amount,
              AppWalletBalance(balanceSats: amount.sats, maxSats: amount.sats),
            ),
          ]),
          edited,
        );
        // A second Continue while it is read waits for the first answer.
        expect(
          transitionSellFlow(
            sellCheckingFundsState,
            const SellAmountChanged(AmountContinuePressed()),
          ).state,
          sellCheckingFundsState,
        );
      });

      test('an outside wallet is not read', () {
        final external = applySell(sellAmountState, const [
          SellSourcePicked(PayinFromExternal(BtcNetwork.bitcoin)),
          SellAmountChanged(AmountTyped('10')),
          SellAmountChanged(AmountContinuePressed()),
        ]);
        expect(external, isA<SellPayoutPick>());
      });
    });

    test('Back from the payout keeps the amount and the source', () {
      final back = applySell(sellPayoutState, const [SellBackPressed()]);
      expect((back as SellAmount).source, sellAppWallet);
      expect((back.amount as AmountEditing).draft.text, '10');
    });
  });
}
