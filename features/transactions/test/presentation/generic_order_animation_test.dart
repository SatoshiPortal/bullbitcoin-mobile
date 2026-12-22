import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart'
    show TransactionPaymentText, TransactionPaymentWord;
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transactions/generated/l10n/transactions_localizations_en.dart';
import 'package:transactions/testing.dart';

/// Orders that are not a Buy, a Sell or a Pay keep the generic network scene
/// they had before the exchange scene: these expectations are the values the
/// code at aef4f30450 returned.
final _labels = TransactionsLocalizationsEn();

Order _withdraw({
  OrderPaymentMethod payin = OrderPaymentMethod.cadBalance,
  OrderPaymentMethod payout = OrderPaymentMethod.bitcoin,
  OrderPayinStatus payinStatus = OrderPayinStatus.inProgress,
  OrderPayoutStatus payoutStatus = OrderPayoutStatus.notStarted,
  OrderStatus status = OrderStatus.inProgress,
}) => Order.withdraw(
  orderId: 'withdraw',
  orderType: OrderType.withdraw,
  message: OrderMessage(code: '', message: ''),
  orderNumber: 5,
  payinAmount: 100,
  payinCurrency: 'CAD',
  payoutAmount: 100,
  payoutCurrency: 'CAD',
  payinMethod: payin,
  payoutMethod: payout,
  orderStatus: status,
  payinStatus: payinStatus,
  payoutStatus: payoutStatus,
  createdAt: DateTime.utc(2026),
  isTestnet: true,
);

TransactionPaymentAnimation? _animation(Order order) =>
    transactionPaymentAnimation(
      TransactionDetailsState(transaction: Transaction(order: order)),
      _labels,
    );

void main() {
  const steps = [
    'Order placed',
    'Payment detected',
    'Payout in progress',
    'Completed',
  ];

  test('a withdraw to Bitcoin keeps the generic Bitcoin scene', () {
    final a = _animation(_withdraw())!;
    expect(a.network, BullPaymentNetwork.bitcoin);
    expect(a.direction, BullPaymentDirection.outgoing);
    expect(a.title, isNull);
    expect(a.progress.exchange, isNull);
    expect(a.progress.steps, steps);
    expect(a.progress.completed, 1);
    expect(a.progress.failedAt, isNull);
    expect(a.phase, BullPaymentPhase.sending);
    expect(a.status, const TransactionPaymentText.text('Payment detected'));
  });

  test('a payin rail wins over the payout rail', () {
    final a = _animation(
      _withdraw(
        payin: OrderPaymentMethod.liquid,
        payout: OrderPaymentMethod.bitcoin,
        payinStatus: OrderPayinStatus.completed,
      ),
    )!;
    expect(a.network, BullPaymentNetwork.liquid);
    expect(a.progress.completed, 2);
    expect(a.status, const TransactionPaymentText.text('Payout in progress'));
  });

  test('a Lightning payout ends as paid', () {
    final a = _animation(
      _withdraw(
        payout: OrderPaymentMethod.lnInvoice,
        payinStatus: OrderPayinStatus.completed,
        payoutStatus: OrderPayoutStatus.completed,
      ),
    )!;
    expect(a.network, BullPaymentNetwork.lightning);
    expect(a.progress.steps.last, 'Paid');
    expect(a.progress.completed, 4);
    expect(a.phase, BullPaymentPhase.success);
    expect(a.status, const TransactionPaymentText.text('Paid'));
  });

  test('a rejected payin fails the second status, as before', () {
    final a = _animation(_withdraw(payinStatus: OrderPayinStatus.rejected))!;
    expect(a.network, BullPaymentNetwork.bitcoin);
    expect(a.phase, BullPaymentPhase.failed);
    expect(a.progress.failedAt, 1);
    expect(a.progress.completed, 1);
    expect(
      a.status,
      const TransactionPaymentText.word(TransactionPaymentWord.failed),
    );
  });

  test('an expired order fails the second status, as before', () {
    final a = _animation(
      _withdraw(
        payinStatus: OrderPayinStatus.awaitingPayment,
        status: OrderStatus.expired,
      ),
    )!;
    expect(a.phase, BullPaymentPhase.failed);
    expect(a.progress.failedAt, 1);
  });

  test('a withdraw with two fiat legs has no animation', () {
    expect(_animation(_withdraw(payout: OrderPaymentMethod.sinpe)), isNull);
  });
}
