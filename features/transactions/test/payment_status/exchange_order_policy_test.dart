import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swaps/order_swaps.dart';
import 'package:transactions/payment_status.dart';
import 'package:transactions/src/domain/transaction_settlement.dart';

import '../presentation/animation_fixtures.dart';

const _four = ['a', 'b', 'c', 'd'];
const _three = ['a', 'b', 'c'];

Order _sell({
  OrderPayinStatus payin = OrderPayinStatus.awaitingPayment,
  OrderPayoutStatus payout = OrderPayoutStatus.notStarted,
  OrderStatus status = OrderStatus.inProgress,
  OrderPaymentMethod method = OrderPaymentMethod.bitcoin,
  OrderPaymentMethod payoutMethod = OrderPaymentMethod.cadBalance,
}) => sellOrder(
  payin: payin,
  payout: payout,
  method: method,
  payoutMethod: payoutMethod,
).copyWith(orderStatus: status);

Order _pay({
  OrderPayinStatus payin = OrderPayinStatus.awaitingPayment,
  OrderPayoutStatus payout = OrderPayoutStatus.notStarted,
  OrderStatus status = OrderStatus.inProgress,
  OrderPaymentMethod method = OrderPaymentMethod.bitcoin,
}) => fiatOnlyPayOrder().copyWith(
  payinMethod: method,
  payinStatus: payin,
  payoutStatus: payout,
  orderStatus: status,
);

BullPaymentProgress _progress(Order order) => payinOrderPaymentProgress(
  steps: payinOrderStepCount(order) == 4 ? _four : _three,
  order: order,
);

BuyOrder _buy({
  OrderPayoutStatus payout = OrderPayoutStatus.notStarted,
  OrderStatus status = OrderStatus.inProgress,
  OrderPaymentMethod method = OrderPaymentMethod.bitcoin,
}) => buyOrder(payout: payout, method: method).copyWith(orderStatus: status);

BullPaymentProgress _buyProgress(BuyOrder order) => buyOrderPaymentProgress(
  steps: buyPaymentNetwork(order) == BullPaymentNetwork.lightning
      ? _three
      : _four,
  order: order,
);

void main() {
  group('sell payout destination', () {
    test('a fiat balance payout is drawn as a fiat balance', () {
      expect(_progress(_sell()).exchange?.fiatBalance, isTrue);
    });

    test('a bank payout is not drawn as a fiat balance', () {
      final order = _sell(payoutMethod: OrderPaymentMethod.sepa);
      expect(_progress(order).exchange?.fiatBalance, isFalse);
    });
  });

  group('sell and pay with an on-chain payin', () {
    test('a payin this app sent is broadcast before the exchange sees it', () {
      final order = _sell(payin: OrderPayinStatus.notStarted);
      final sent = payinOrderPaymentProgress(
        steps: _four,
        order: order,
        payinSent: true,
      );
      expect(sent.completed, 1);
      expect(sent.currentState, BullPaymentStepState.broadcast);
      // Never moves an order the exchange already took further back.
      final received = payinOrderPaymentProgress(
        steps: _four,
        order: _sell(payin: OrderPayinStatus.completed),
        payinSent: true,
      );
      expect(received.completed, 2);
    });

    for (final (name, order) in [('sell', _sell()), ('pay', _pay())]) {
      test('$name has four statuses over four legs', () {
        final progress = _progress(order);
        expect(progress.total, 4);
        expect(progress.exchange?.legs, [
          BullExchangeLeg.payin,
          BullExchangeLeg.payin,
          BullExchangeLeg.seal,
          BullExchangeLeg.payout,
        ]);
        expect(progress.exchange?.broadcastSteps, {1});
        expect(progress.exchange?.wallet, BullExchangeWallet.bitcoin);
      });
    }

    test('the kind follows the order', () {
      expect(_progress(_sell()).exchange?.kind, BullExchangeKind.sell);
      expect(_progress(_pay()).exchange?.kind, BullExchangeKind.pay);
    });

    test('a payin not started is signing', () {
      for (final payin in [
        OrderPayinStatus.notStarted,
        OrderPayinStatus.awaitingPayment,
        OrderPayinStatus.unknown,
      ]) {
        final progress = _progress(_sell(payin: payin));
        expect(progress.completed, 0, reason: payin.name);
        expect(progress.currentState, BullPaymentStepState.active);
        expect(
          payinOrderPaymentPhase(_sell(payin: payin)),
          BullPaymentPhase.sending,
        );
      }
    });

    test('a payin seen waits for its confirmation', () {
      for (final payin in [
        OrderPayinStatus.inProgress,
        OrderPayinStatus.underReview,
        OrderPayinStatus.awaitingConfirmation,
      ]) {
        final progress = _progress(_sell(payin: payin));
        expect(progress.completed, 1, reason: payin.name);
        expect(progress.currentState, BullPaymentStepState.broadcast);
      }
    });

    test('a confirmed payin is in the payout', () {
      final progress = _progress(_sell(payin: OrderPayinStatus.completed));
      expect(progress.completed, 2);
      expect(progress.currentState, BullPaymentStepState.active);
    });

    test('a completed payout is success on the last status', () {
      final order = _sell(
        payin: OrderPayinStatus.completed,
        payout: OrderPayoutStatus.completed,
      );
      expect(payinOrderPaymentPhase(order), BullPaymentPhase.success);
      expect(_progress(order).completed, 4);
    });

    test('an order that ended before its payin fails the payin status', () {
      for (final status in [
        OrderStatus.expired,
        OrderStatus.orderExpired,
        OrderStatus.canceled,
        OrderStatus.failed,
      ]) {
        final order = _sell(status: status);
        expect(payinOrderPaymentPhase(order), BullPaymentPhase.failed);
        expect(_progress(order).failedAt, 1, reason: status.name);
      }
    });

    test('a rejected payin fails after it was seen', () {
      final order = _sell(payin: OrderPayinStatus.rejected);
      expect(payinOrderPaymentPhase(order), BullPaymentPhase.failed);
      expect(_progress(order).failedAt, 2);
    });

    test('a failed payout fails the last status', () {
      for (final payout in [
        OrderPayoutStatus.failed,
        OrderPayoutStatus.canceled,
      ]) {
        final order = _pay(payin: OrderPayinStatus.completed, payout: payout);
        expect(payinOrderPaymentPhase(order), BullPaymentPhase.failed);
        expect(_progress(order).failedAt, 3, reason: payout.name);
      }
    });
  });

  group('sell and pay with a Lightning payin', () {
    test('a sent payin waits for the exchange to receive it', () {
      final order = _sell(
        payin: OrderPayinStatus.notStarted,
        method: OrderPaymentMethod.lnInvoice,
      );
      final sent = payinOrderPaymentProgress(
        steps: _three,
        order: order,
        payinSent: true,
      );
      expect(sent.completed, 0);
    });

    final method = OrderPaymentMethod.lnInvoice;

    test('three statuses, no broadcast', () {
      final progress = _progress(_sell(method: method));
      expect(progress.total, 3);
      expect(progress.exchange?.legs, [
        BullExchangeLeg.payin,
        BullExchangeLeg.seal,
        BullExchangeLeg.payout,
      ]);
      expect(progress.exchange?.broadcastSteps, isEmpty);
      expect(progress.exchange?.wallet, BullExchangeWallet.lightning);
    });

    test('the payin received moves to the second status', () {
      for (final payin in [
        OrderPayinStatus.notStarted,
        OrderPayinStatus.inProgress,
      ]) {
        expect(_progress(_sell(method: method, payin: payin)).completed, 0);
      }
      final received = _progress(
        _sell(method: method, payin: OrderPayinStatus.completed),
      );
      expect(received.completed, 1);
      expect(received.currentState, BullPaymentStepState.active);
    });

    test(
      'an expired order fails the second status, a failed payout the last',
      () {
        expect(
          _progress(_sell(method: method, status: OrderStatus.expired))
              .failedAt,
          1,
        );
        expect(
          _progress(
            _pay(
              method: method,
              payin: OrderPayinStatus.completed,
              payout: OrderPayoutStatus.failed,
            ),
          ).failedAt,
          2,
        );
      },
    );
  });

  group('pay with no chain leg', () {
    test('a fiat payin is three statuses with no wallet', () {
      final order = _pay(
        method: OrderPaymentMethod.sinpe,
        payin: OrderPayinStatus.completed,
      );
      final progress = _progress(order);
      expect(progress.total, 3);
      expect(progress.exchange?.wallet, isNull);
      expect(progress.exchange?.fiatBalance, isFalse);
      expect(progress.completed, 1);
    });

    test('a fiat balance payin is drawn from the fiat balance', () {
      final order = _pay(method: OrderPaymentMethod.usdBalance);
      expect(_progress(order).exchange?.fiatBalance, isTrue);
    });

    test('a completed payout is success', () {
      final order = _pay(
        method: OrderPaymentMethod.sinpe,
        payin: OrderPayinStatus.completed,
        payout: OrderPayoutStatus.completed,
      );
      expect(payinOrderPaymentPhase(order), BullPaymentPhase.success);
      expect(_progress(order).completed, 3);
    });
  });

  test('an order that is neither a sell nor a pay has no scene', () {
    expect(payinOrderExchangeScene(buyOrder()), isNull);
  });

  group('buy', () {
    test('the scene follows the payout rail', () {
      final onChain = _buyProgress(_buy());
      expect(onChain.exchange?.kind, BullExchangeKind.buy);
      expect(onChain.exchange?.wallet, BullExchangeWallet.bitcoin);
      expect(onChain.exchange?.legs, [
        BullExchangeLeg.seal,
        BullExchangeLeg.seal,
        BullExchangeLeg.payout,
        BullExchangeLeg.payout,
      ]);
      expect(onChain.exchange?.broadcastSteps, {2});
      expect(
        _buyProgress(_buy(method: OrderPaymentMethod.liquid)).exchange?.wallet,
        BullExchangeWallet.liquid,
      );
      final lightning = _buyProgress(
        _buy(method: OrderPaymentMethod.lnInvoice),
      );
      expect(lightning.exchange?.wallet, BullExchangeWallet.lightning);
      expect(lightning.exchange?.legs, [
        BullExchangeLeg.seal,
        BullExchangeLeg.seal,
        BullExchangeLeg.payout,
      ]);
    });

    test('a payout that failed or was canceled fails after it started', () {
      for (final method in [
        OrderPaymentMethod.bitcoin,
        OrderPaymentMethod.lnInvoice,
      ]) {
        for (final payout in [
          OrderPayoutStatus.failed,
          OrderPayoutStatus.canceled,
        ]) {
          final order = _buy(payout: payout, method: method);
          expect(buyOrderPaymentPhase(order), BullPaymentPhase.failed);
          expect(
            _buyProgress(order).failedAt,
            2,
            reason: '${method.name} ${payout.name}',
          );
        }
      }
    });

    test('an order that ended before its payout fails the payout status', () {
      final order = _buy(status: OrderStatus.canceled);
      expect(buyOrderPaymentPhase(order), BullPaymentPhase.failed);
      expect(_buyProgress(order).failedAt, 1);
    });
  });

  group('order swap', () {
    BullPaymentProgress progress(OrderSwapRecord record) =>
        orderSwapDetailsProgress(
          steps: List.generate(
            orderSwapPayoutObservable(record) ? 5 : 4,
            (i) => '$i',
          ),
          record: record,
        );

    test('a Lightning payout has four legs', () {
      final record = orderSwap(out: OrderSwapNetwork.lightning);
      expect(progress(record).exchange?.kind, BullExchangeKind.orderSwap);
      expect(progress(record).exchange?.wallet, BullExchangeWallet.lightning);
      expect(progress(record).exchange?.legs, [
        BullExchangeLeg.payin,
        BullExchangeLeg.payin,
        BullExchangeLeg.seal,
        BullExchangeLeg.payout,
      ]);
      expect(progress(record).exchange?.broadcastSteps, {1});
    });

    test(
      'a payout to an app wallet has a fifth leg and a broadcast status',
      () {
        final record = orderSwap(
          out: OrderSwapNetwork.liquid,
          destinationWalletId: 'destination',
        );
        expect(progress(record).exchange?.wallet, BullExchangeWallet.liquid);
        expect(progress(record).exchange?.legs.length, 5);
        expect(progress(record).exchange?.broadcastSteps, {1, 3});
      },
    );

    test('the order swap statuses are unchanged by the scene', () {
      final record = orderSwap(
        status: OrderSwapLocalStatus.payoutInProgress,
        out: OrderSwapNetwork.lightning,
      );
      expect(progress(record).completed, 2);
    });
  });
}
