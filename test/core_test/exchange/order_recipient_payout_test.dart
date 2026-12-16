import 'package:bb_mobile/core/exchange/data/models/order_model.dart';
import 'package:bb_mobile/core/exchange/domain/entity/order.dart';
import 'package:flutter_test/flutter_test.dart';

/// `sellToRecipient` answers with a Fiat Payment order when the recipient is a
/// third party and with a Sell order when it is one of the user's own accounts.
/// Pay and the EUR bank payout must read both as the same payment, and must
/// never read a sell to an in-app balance as one.
void main() {
  Order order({
    required OrderType type,
    required OrderPaymentMethod payoutMethod,
  }) => OrderModel.fromJson({
    'orderId': 'order-1',
    'orderType': type.value,
    'orderNumber': 42,
    'payinAmount': 0.001,
    'payinCurrency': 'BTC',
    'payoutAmount': 100.0,
    'payoutCurrency': 'EUR',
    'orderStatus': OrderStatus.inProgress.value,
    'payinStatus': OrderPayinStatus.awaitingPayment.value,
    'payoutStatus': OrderPayoutStatus.notStarted.value,
    'createdAt': '2026-12-16T12:00:00.000Z',
    'confirmationDeadline': '2026-12-16T12:05:00.000Z',
    'message': <String, dynamic>{'code': '', 'message': ''},
    'payinMethod': OrderPaymentMethod.liquid.value,
    'payoutMethod': payoutMethod.value,
    'triggerType': 'MANUAL',
    'liquidAddress': 'lq1-payin-address',
    'beneficiaryName': 'Own Account',
    'beneficiaryAccountNumber': 'GB00TEST',
    'paymentDescription': 'rent',
    'bip21URI': 'liquidnetwork:lq1-payin-address?amount=0.001',
  }).toEntity(isTestnet: true);

  test('a fiat payment to a third party is returned as it is', () {
    final payment = order(
      type: OrderType.fiatPayment,
      payoutMethod: OrderPaymentMethod.sepa,
    );

    expect(payment.asRecipientPayout, same(payment));
  });

  test('a sell to the user\'s own account is the same payment', () {
    final sell = order(
      type: OrderType.sell,
      payoutMethod: OrderPaymentMethod.sepa,
    );

    final payment = sell.asRecipientPayout;

    expect(payment, isA<FiatPaymentOrder>());
    expect(payment?.orderType, OrderType.sell);
    expect(payment?.orderId, 'order-1');
    expect(payment?.orderNumber, 42);
    expect(payment?.payinAmount, 0.001);
    expect(payment?.payoutAmount, 100.0);
    expect(payment?.payoutMethod, OrderPaymentMethod.sepa);
    expect(payment?.liquidAddress, 'lq1-payin-address');
    expect(payment?.beneficiaryName, 'Own Account');
    expect(payment?.beneficiaryAccountNumber, 'GB00TEST');
    expect(payment?.paymentDescription, 'rent');
    expect(payment?.bip21URI, 'liquidnetwork:lq1-payin-address?amount=0.001');
    expect(
      payment?.confirmationDeadline,
      DateTime.parse('2026-12-16T12:05:00.000Z'),
    );
    expect(payment?.isTestnet, isTrue);
  });

  test('a sell to an in-app balance is not a recipient payout', () {
    final sell = order(
      type: OrderType.sell,
      payoutMethod: OrderPaymentMethod.eurBalance,
    );

    expect(sell.asRecipientPayout, isNull);
  });

  test('an order of another type is not a recipient payout', () {
    final buy = order(
      type: OrderType.buy,
      payoutMethod: OrderPaymentMethod.sepa,
    );

    expect(buy.asRecipientPayout, isNull);
  });
}
