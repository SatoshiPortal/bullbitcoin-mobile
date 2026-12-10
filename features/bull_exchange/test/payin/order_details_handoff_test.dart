import 'package:bull_exchange/src/payin/ui/order_details_handoff.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transactions/routes.dart' show PendingOrder, PendingOrderStage;

import '../sell/sell_fixtures.dart';

const _target = OnchainDeposit('bc1qdeposit');

PayinState<Object?> _verifying(Order order) =>
    PayinVerifying<Object?>(order, _target, 1, null, null);

PayinState<Object?> _external(Order order) => PayinExternal<Object?>(
  order,
  _target,
  WatchWatching<Order>(order, 0, 0, 1),
);

void main() {
  late List<PendingOrder> opened;
  late OrderDetailsHandoff handoff;

  setUp(() {
    opened = [];
    handoff = OrderDetailsHandoff(opened.add);
  });

  test('opens once per attempt and follows the payin out', () {
    final order = sellOrder();
    handoff
      ..paying(_verifying(order))
      ..paying(_verifying(order));
    expect(opened, hasLength(1));
    final pending = opened.single;
    expect(pending.stage.value, PendingOrderStage.confirming);

    handoff.paying(
      PayinWatching<Object?>(
        order,
        _target,
        'payin',
        WatchWatching<Order>(order, 0, 0, 1),
      ),
    );
    expect(pending.stage.value, PendingOrderStage.confirmed);
    expect(pending.payinTxId.value, 'payin');

    final received = sellOrder(payinStatus: OrderPayinStatus.completed);
    handoff.confirmed(received);
    expect(pending.order.value, received);
    expect(pending.payinTxId.value, 'payin');
    expect(handoff.isOpen, isTrue);
  });

  test('an action for the user closes it; a retry opens it again', () {
    final order = sellOrder();
    handoff
      ..paying(_verifying(order))
      ..paying(_external(order));
    expect(opened.single.stage.value, PendingOrderStage.failed);
    expect(handoff.isOpen, isFalse);

    handoff.paying(_verifying(order));
    expect(opened, hasLength(2));
    expect(opened.last.stage.value, PendingOrderStage.confirming);
  });

  test('a payjoin negotiation can be left, with no payin yet', () {
    final order = sellOrder();
    handoff.paying(
      PayinPayjoinNegotiating<Object?>(order, _target, 1, 'session', 'tx'),
    );
    final pending = opened.single;
    expect(pending.stage.value, PendingOrderStage.confirmed);
    expect(pending.payinTxId.value, isNull);
    expect(pending.payjoinRequested, isTrue);
  });

  test('nothing opens for a state that needs the user', () {
    handoff
      ..paying(_external(sellOrder()))
      ..fail()
      ..confirmed(sellOrder());
    expect(opened, isEmpty);
    expect(handoff.isOpen, isFalse);
  });
}
