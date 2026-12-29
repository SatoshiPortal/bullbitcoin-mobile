import 'package:bull_exchange/src/buy/presentation/buy_flow.dart';
import 'package:bull_exchange/src/reopen/presentation/reopen_flow.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_test/flutter_test.dart';

import '../sell/sell_fixtures.dart';
import 'reopen_fixtures.dart';

final _late = DateTime.utc(2026, 11, 24, 13);

ReopenFlowNext _apply(ReopenFlowState state, List<ReopenFlowEvent> events) {
  var next = ReopenFlowNext(state);
  for (final event in events) {
    next = transitionReopenFlow(next.state, event);
  }
  return next;
}

ReopenReview _sellReview() => reopenReview(sellOrder());

void main() {
  test('needs a signed-in account', () {
    expect(reopenFlowStart(null).state, isA<ReopenSessionEnded>());
    expect(
      transitionReopenFlow(_sellReview(), const ReopenSessionLost()).state,
      isA<ReopenSessionEnded>(),
    );
  });

  test('an unreadable order can be read again', () {
    final failed = transitionReopenFlow(
      reopenFlowStart(sellSession).state,
      ReopenLoaded(1, const ReadMissing(), sellNow),
    ).state;
    expect((failed as ReopenLoading).problem, isNotNull);
    final retried = transitionReopenFlow(failed, const ReopenRetryPressed());
    expect((retried.effects.single as ReopenLoad).attempt, 2);
  });

  test('an order that moved on has nothing to confirm', () {
    for (final order in [
      reopenBuy(status: OrderStatus.inProgress),
      reopenBuy(status: OrderStatus.canceled),
      sellOrder(payinStatus: OrderPayinStatus.inProgress),
    ]) {
      expect(reopenLoaded(order), isA<ReopenClosed>());
    }
  });

  group('a purchase', () {
    test('opens its review, and Back leaves without touching the order', () {
      final review = reopenLoaded(reopenBuy());
      expect(review, isA<ReopenReview>());
      final back = _apply(review, const [ReopenBackPressed()]);
      expect(back.state, isA<ReopenClosed>());
      expect(
        (back.effects.single as ReopenQuoteEffect).effect,
        isA<OrderStopTimers<void>>(),
      );
    });

    test('is confirmed once, then its payout is watched', () {
      final confirming = _apply(reopenLoaded(reopenBuy()), [
        ReopenConfirmPressed(sellNow),
      ]);
      expect(confirming.state, isA<ReopenConfirming>());
      expect(
        confirming.effects.whereType<ReopenConfirmEffect>().single.effect,
        isA<ConfirmSend<BuyConfirmTarget>>(),
      );
      expect(
        _apply(confirming.state, [ReopenConfirmPressed(sellNow)]).effects,
        isEmpty,
      );
      final bought = _apply(confirming.state, [
        ReopenConfirmChanged(
          ConfirmAnswered(
            1,
            GateAdmitted(WriteDone(reopenBuy(status: OrderStatus.inProgress))),
          ),
        ),
      ]);
      expect(bought.state, isA<ReopenBought>());
      expect(bought.effects.whereType<ReopenWatchEffect>(), isNotEmpty);
    });

    test('a lapsed price is refreshed, never confirmed', () {
      final next = _apply(reopenLoaded(reopenBuy()), [
        ReopenConfirmPressed(_late),
      ]);
      final review = next.state as ReopenReview;
      expect(review.quote.status, isA<QuoteRefreshing>());
      expect(review.notice, isA<BuyQuoteLapsed>());
      expect(next.effects.whereType<ReopenConfirmEffect>(), isEmpty);
    });

    test('a refused confirmation returns to the review with its reason', () {
      final next = _apply(reopenLoaded(reopenBuy()), [
        ReopenConfirmPressed(sellNow),
        const ReopenConfirmChanged(
          ConfirmAnswered(1, GateAdmitted(WriteRefused(ExchangeRefusal()))),
        ),
      ]);
      expect((next.state as ReopenReview).notice, isA<BuyConfirmNotApplied>());
    });
  });

  group('a sale', () {
    test('asks which wallet pays, on the order’s network only', () {
      final pick = reopenLoaded(sellOrder());
      expect(pick, isA<ReopenSourcePick>());
      expect(
        _apply(pick, const [
          ReopenSourcePicked(PayinFromExternal(BtcNetwork.liquid)),
        ]).state,
        same(pick),
      );
      expect(_sellReview().source, sellAppWallet);
    });

    test('Back goes to the wallets, then out', () {
      final pick = _apply(_sellReview(), const [ReopenBackPressed()]).state;
      expect(pick, isA<ReopenSourcePick>());
      expect(
        _apply(pick, const [ReopenBackPressed()]).state,
        isA<ReopenClosed>(),
      );
    });

    test('is never paid before its fee is known', () {
      final loading = _apply(reopenLoaded(sellOrder()), const [
        ReopenSourcePicked(sellAppWallet),
      ]).state;
      expect(
        _apply(loading, [ReopenConfirmPressed(sellNow)]).state,
        same(loading),
      );
    });

    test('is paid at a live price only', () {
      final paying = _apply(_sellReview(), [ReopenConfirmPressed(sellNow)]);
      expect((paying.state as ReopenPaying).payin, isA<PayinBuilding>());
      expect(
        _apply(paying.state, [ReopenConfirmPressed(sellNow)]).effects,
        isEmpty,
      );

      final lapsed = _apply(_sellReview(), [ReopenConfirmPressed(_late)]);
      expect(
        (lapsed.state as ReopenReview).quote.status,
        isA<QuoteRefreshing>(),
      );
      expect(
        _apply(lapsed.state, [ReopenConfirmPressed(sellNow)]).state,
        same(lapsed.state),
      );
    });

    test('a new price replaces the old one on the review', () {
      final refreshing = _apply(_sellReview(), const [
        ReopenQuoteChanged(OrderLockDue('s-1')),
      ]);
      expect(
        (refreshing.effects.single as ReopenQuoteEffect).effect,
        isA<OrderRefresh<void>>(),
      );
      final next =
          _apply(refreshing.state, [
                ReopenQuoteChanged(
                  OrderRefreshed(
                    's-1',
                    ReadGot(sellOrder().copyWith(payinAmount: 0.0003)),
                  ),
                ),
              ]).state
              as ReopenReview;
      expect(next.order.payinAmount, 0.0003);
      expect(next.quote.status, isA<QuoteLive>());
    });

    test('a Lightning one opens its invoice at once, and Back leaves', () {
      final paying = reopenLoaded(reopenLightning) as ReopenPaying;
      expect(paying.payin, isA<PayinExternal>());
      expect(paying.source, const PayinFromExternal(BtcNetwork.lightning));
    });

    test('a lapsed Lightning invoice is refreshed first', () {
      final review = reopenLoaded(reopenLightning, at: _late) as ReopenReview;
      expect(review.quote.status, isA<QuoteRefreshing>());
      expect(
        _apply(review, const [ReopenBackPressed()]).state,
        isA<ReopenClosed>(),
      );
    });
  });
}
