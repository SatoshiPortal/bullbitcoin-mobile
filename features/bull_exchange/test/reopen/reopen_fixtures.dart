import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/src/reopen/presentation/reopen_flow.dart';
import 'package:exchange/exchange.dart';

import '../sell/sell_fixtures.dart';

BuyOrder reopenBuy({OrderStatus status = OrderStatus.awaitingConfirmation}) =>
    Order.buy(
      orderId: 'b-1',
      orderType: OrderType.buy,
      message: OrderMessage(code: '', message: ''),
      orderNumber: 2,
      payinAmount: 100,
      payinCurrency: 'CAD',
      payoutAmount: 0.001,
      payoutCurrency: 'BTC',
      payinMethod: OrderPaymentMethod.cadBalance,
      payoutMethod: OrderPaymentMethod.bitcoin,
      orderStatus: status,
      payinStatus: OrderPayinStatus.notStarted,
      payoutStatus: OrderPayoutStatus.notStarted,
      confirmationDeadline: DateTime.utc(2026, 11, 24, 12),
      createdAt: DateTime.utc(2026, 11, 24, 10),
      bitcoinAddress: 'bc1qbuyer',
      environment: ExchangeEnvironment.mainnet,
    ) as BuyOrder;

final reopenLightning = sellOrder().copyWith(
  payinMethod: OrderPaymentMethod.lnInvoice,
  bitcoinAddress: null,
  lightningInvoice: 'lnbc1',
);

ReopenFlowState reopenLoaded(Order order, {DateTime? at}) =>
    transitionReopenFlow(
      reopenFlowStart(sellSession).state,
      ReopenLoaded(1, ReadGot(order), at ?? sellNow),
    ).state;

/// The review of [order], paid from the app's on-chain wallet.
ReopenReview reopenReview(Order order) {
  var state = reopenLoaded(order);
  for (final event in const [
    ReopenSourcePicked(sellAppWallet),
    ReopenSpendChanged(SpendFeesLoaded(1, sellFees)),
  ]) {
    state = transitionReopenFlow(state, event).state;
  }
  return state as ReopenReview;
}

Order reopenPay() => Order.fiatPayment(
  orderId: 'p-1',
  orderType: OrderType.fiatPayment,
  message: OrderMessage(code: '', message: ''),
  orderNumber: 3,
  payinAmount: 0.0002,
  payinCurrency: 'BTC',
  payoutAmount: 10,
  payoutCurrency: 'EUR',
  payinMethod: OrderPaymentMethod.bitcoin,
  payoutMethod: OrderPaymentMethod.sepa,
  orderStatus: OrderStatus.inProgress,
  payinStatus: OrderPayinStatus.awaitingPayment,
  payoutStatus: OrderPayoutStatus.notStarted,
  confirmationDeadline: DateTime.utc(2026, 11, 24, 12),
  createdAt: DateTime.utc(2026, 11, 24, 10),
  bitcoinAddress: 'bc1qdeposit',
  beneficiaryName: 'Marie Curie',
  beneficiaryAccountNumber: 'FR7630006000011234567890189',
  environment: ExchangeEnvironment.mainnet,
);
