import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swaps/order_swaps.dart';
import 'package:transactions/payment_status.dart';
import 'package:transactions/src/domain/transaction_settlement.dart';

import '../presentation/animation_fixtures.dart';

void main() {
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
