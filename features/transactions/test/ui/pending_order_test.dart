import 'package:exchange/exchange.dart' show OrderPayoutStatus;
import 'package:flutter_test/flutter_test.dart';
import 'package:transactions/routes.dart' show PendingOrder, PendingOrderStage;

import '../presentation/animation_fixtures.dart';

void main() {
  test('confirms, then carries the flow reads', () {
    final reviewed = sellOrder();
    final pending = PendingOrder(reviewed);
    expect(pending.stage.value, PendingOrderStage.confirming);
    expect(pending.order.value, reviewed);

    final confirmed = sellOrder();
    pending.confirmed(confirmed, payinTxId: 'payin');
    expect(pending.stage.value, PendingOrderStage.confirmed);
    expect(pending.payinTxId.value, 'payin');

    // A later read keeps the payin already sent.
    final later = sellOrder(payout: OrderPayoutStatus.completed);
    pending.confirmed(later);
    expect(pending.order.value, later);
    expect(pending.payinTxId.value, 'payin');
  });

  test('a failure closes it for good', () {
    final pending = PendingOrder(sellOrder())..fail();
    expect(pending.stage.value, PendingOrderStage.failed);
    pending.confirmed(sellOrder(), payinTxId: 'payin');
    expect(pending.stage.value, PendingOrderStage.failed);
    expect(pending.payinTxId.value, isNull);
  });
}
