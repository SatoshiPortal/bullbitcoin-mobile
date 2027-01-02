import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transactions/payment_status.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/transaction_payment_animation.dart';
import 'package:transactions_pages/transactions_pages.dart';

import 'animation_fixtures.dart';

final labels = TransactionsLocalizationsEn();

final _now = DateTime.utc(2026, 1, 1, 12);
final _batch = _now.add(const Duration(hours: 1));

TransactionPaymentAnimation _play(
  Order order, {
  PayjoinSession? payjoin,
  String? walletTxId,
  bool paying = false,
  bool payinSent = false,
  bool payjoinRequested = false,
}) => withClock(
  Clock.fixed(_now),
  () =>
      transactionPaymentAnimation(
        TransactionDetailsState(
          transaction: Transaction(
            order: order,
            payjoin: payjoin,
            walletTransaction: walletTxId == null ? null : walletTx(walletTxId),
          ),
        ),
        labels,
        paying: paying,
        payinSent: payinSent,
        payjoinRequested: payjoinRequested,
      ) ??
      fail('The order has no animation.'),
);

BuyOrder _buy({
  OrderStatus status = OrderStatus.inProgress,
  OrderPayinStatus payin = OrderPayinStatus.completed,
  OrderPayoutStatus payout = OrderPayoutStatus.notStarted,
  OrderPaymentMethod method = OrderPaymentMethod.bitcoin,
  String? txId,
  DateTime? scheduled,
  OrderPayjoinDetails? payjoin,
}) => buyOrder(payout: payout, method: method).copyWith(
  orderStatus: status,
  payinStatus: payin,
  bitcoinAddress: 'bc1q',
  bitcoinTransactionId: txId,
  scheduledPayoutTime: scheduled,
  payjoinDetails: payjoin,
);

Order _sell({
  OrderStatus status = OrderStatus.inProgress,
  OrderPayinStatus payin = OrderPayinStatus.awaitingPayment,
  OrderPayoutStatus payout = OrderPayoutStatus.notStarted,
  OrderPaymentMethod method = OrderPaymentMethod.bitcoin,
  PayinAmountChanged? changed,
}) => (sellOrder(payin: payin, payout: payout, method: method) as SellOrder)
    .copyWith(orderStatus: status, payinAmountChanged: changed);

FiatPaymentOrder _pay({
  OrderStatus status = OrderStatus.inProgress,
  OrderPayinStatus payin = OrderPayinStatus.awaitingPayment,
  OrderPayoutStatus payout = OrderPayoutStatus.notStarted,
  OrderPaymentMethod method = OrderPaymentMethod.bitcoin,
  OrderPaymentMethod payoutMethod = OrderPaymentMethod.sepa,
  PayinAmountChanged? changed,
  String code = '',
}) => (fiatOnlyPayOrder() as FiatPaymentOrder).copyWith(
  orderStatus: status,
  payinStatus: payin,
  payoutStatus: payout,
  payinMethod: method,
  payinAmount: .001,
  payinCurrency: 'BTC',
  payoutMethod: payoutMethod,
  payinAmountChanged: changed,
  message: OrderMessage(code: code, message: ''),
);

TransactionPaymentText? _text(String? text) =>
    text == null ? null : TransactionPaymentText.text(text);

void main() {
  test('only a claimed voucher says the bitcoin is in the wallet', () {
    for (final (method, line, details) in [
      (
        OrderPaymentMethod.lnUrl,
        labels.paymentOrderBitcoinReceived,
        labels.paymentOrderBitcoinReceivedDetails,
      ),
      (OrderPaymentMethod.lnInvoice, labels.paymentOrderBitcoinSent, null),
      (OrderPaymentMethod.lnAddress, labels.paymentOrderBitcoinSent, null),
    ]) {
      final a = _play(
        _buy(
          status: OrderStatus.completed,
          payout: OrderPayoutStatus.completed,
          method: method,
        ),
      );
      expect(a.statusLine, _text(line));
      expect(a.explanation, _text(details));
    }
  });

  const bitcoinBuy = ['Bought', 'Preparing', 'In batch', 'Sent'];
  const onChainSell = ['Sending', 'Sent', 'Confirmed', 'In your balance'];
  const onChainPay = ['Sending', 'Sent', 'Payout in progress', 'Payout sent'];

  for (final (name, animation, stage, steps, done, headline, line) in [
    (
      'a buy nobody confirmed',
      () => _play(
        _buy(
          status: OrderStatus.awaitingConfirmation,
          payin: OrderPayinStatus.notStarted,
        ),
      ),
      ExchangeOrderStage.unconfirmed,
      bitcoinBuy,
      0,
      'Awaiting confirmation',
      null,
    ),
    (
      'a buy this app confirms',
      () => _play(
        _buy(
          status: OrderStatus.awaitingConfirmation,
          payin: OrderPayinStatus.notStarted,
        ),
        paying: true,
      ),
      ExchangeOrderStage.buying,
      bitcoinBuy,
      0,
      'Buying bitcoin…',
      null,
    ),
    (
      'a paid buy',
      () => _play(_buy()),
      ExchangeOrderStage.preparing,
      bitcoinBuy,
      1,
      'You bought bitcoin',
      'Payout in progress',
    ),
    (
      'a buy on the network after its batch',
      () => _play(
        _buy(
          payout: OrderPayoutStatus.scheduled,
          txId: 'tx',
          scheduled: _batch,
        ),
      ),
      ExchangeOrderStage.done,
      bitcoinBuy,
      4,
      'You bought bitcoin',
      'Bitcoin sent',
    ),
    (
      'a buy sent on its own',
      () => _play(_buy(payout: OrderPayoutStatus.inProgress, txId: 'tx')),
      ExchangeOrderStage.done,
      ['Bought', 'Preparing', 'Sent'],
      3,
      'You bought bitcoin',
      'Bitcoin sent',
    ),
    (
      'a Lightning buy',
      () => _play(_buy(method: OrderPaymentMethod.lnInvoice)),
      ExchangeOrderStage.sendingLightning,
      ['Bought', 'Sending', 'Received'],
      1,
      'You bought bitcoin',
      'Payout in progress',
    ),
    (
      'a Lightning buy that could not be paid out',
      () => _play(
        _buy(
          method: OrderPaymentMethod.lnInvoice,
          payout: OrderPayoutStatus.failed,
        ),
      ),
      ExchangeOrderStage.payoutFailed,
      ['Bought', 'Sending', 'Failed'],
      2,
      'Payout failed',
      null,
    ),
    (
      'a voucher to claim',
      () => _play(
        _buy(
          method: OrderPaymentMethod.lnUrl,
          payout: OrderPayoutStatus.awaitingClaim,
        ),
      ),
      ExchangeOrderStage.awaitingClaim,
      ['Bought', 'Awaiting claim', 'Received'],
      1,
      'You bought bitcoin',
      'Awaiting claim',
    ),
    (
      'an expired buy',
      () => _play(
        _buy(status: OrderStatus.expired, payin: OrderPayinStatus.notStarted),
      ),
      ExchangeOrderStage.expired,
      ['Expired', 'Preparing', 'In batch', 'Sent'],
      0,
      'Order expired',
      null,
    ),
    (
      'a sell this app sends',
      () => _play(_sell(), paying: true),
      ExchangeOrderStage.sending,
      onChainSell,
      0,
      'Sending your bitcoin…',
      null,
    ),
    (
      'a sell nobody paid',
      () => _play(_sell()),
      ExchangeOrderStage.awaitingPayment,
      onChainSell,
      0,
      'Awaiting payment',
      null,
    ),
    (
      'a sell this app sent before the exchange saw it',
      () => _play(_sell(), payinSent: true),
      ExchangeOrderStage.sent,
      onChainSell,
      2,
      'You sold bitcoin',
      'Waiting for confirmation',
    ),
    (
      'a sent sell past its deadline',
      () => _play(_sell(status: OrderStatus.expired), walletTxId: 'payin'),
      ExchangeOrderStage.sent,
      onChainSell,
      2,
      'You sold bitcoin',
      'Waiting for confirmation',
    ),
    (
      'a sell past its deadline',
      () => _play(_sell(status: OrderStatus.expired)),
      ExchangeOrderStage.expired,
      ['Expired', 'Sent', 'Confirmed', 'In your balance'],
      0,
      'Deadline expired',
      null,
    ),
    (
      'a confirmed sell',
      () => _play(_sell(payin: OrderPayinStatus.completed)),
      ExchangeOrderStage.payingOut,
      onChainSell,
      3,
      'You sold bitcoin',
      'Payout in progress',
    ),
    (
      'a credited sell',
      () => _play(
        _sell(
          payin: OrderPayinStatus.completed,
          payout: OrderPayoutStatus.completed,
        ),
      ),
      ExchangeOrderStage.done,
      onChainSell,
      4,
      'You sold bitcoin',
      'In your balance',
    ),
    (
      'a Lightning sell',
      () => _play(
        _sell(
          payin: OrderPayinStatus.completed,
          method: OrderPaymentMethod.lnInvoice,
        ),
      ),
      ExchangeOrderStage.payingOut,
      ['Paying', 'Received', 'In your balance'],
      2,
      'You sold bitcoin',
      'Payout in progress',
    ),
    (
      'a confirmed pay',
      () => _play(_pay(payin: OrderPayinStatus.completed)),
      ExchangeOrderStage.payingOut,
      onChainPay,
      2,
      'Payment sent',
      'Payout in progress',
    ),
    (
      'a late pay',
      () => _play(
        _pay(
          payin: OrderPayinStatus.completed,
          payout: OrderPayoutStatus.inProgress,
          code: 'PAYOUT_PROCESSING_DELAYED',
        ),
      ),
      ExchangeOrderStage.payoutDelayed,
      onChainPay,
      2,
      'Payment sent',
      'Payout delayed',
    ),
    (
      'a paid bill',
      () => _play(
        _pay(
          payin: OrderPayinStatus.completed,
          payout: OrderPayoutStatus.completed,
          payoutMethod: OrderPaymentMethod.billPayment,
        ),
      ),
      ExchangeOrderStage.done,
      onChainPay,
      4,
      'Payment sent',
      'Bill payment sent',
    ),
    (
      'a pay that could not be paid out',
      () => _play(
        _pay(
          payin: OrderPayinStatus.completed,
          payout: OrderPayoutStatus.failed,
        ),
      ),
      ExchangeOrderStage.payoutFailed,
      ['Sending', 'Sent', 'Payout in progress', 'Failed'],
      3,
      'Payout failed',
      null,
    ),
    (
      'a cancelled pay',
      () => _play(_pay(status: OrderStatus.canceled)),
      ExchangeOrderStage.cancelled,
      ['Cancelled', 'Sent', 'Payout in progress', 'Payout sent'],
      0,
      'Order cancelled',
      null,
    ),
    (
      'a pay cancelled after its bitcoin left',
      () => _play(_pay(status: OrderStatus.canceled), payinSent: true),
      ExchangeOrderStage.cancelled,
      ['Sending', 'Cancelled', 'Payout in progress', 'Payout sent'],
      1,
      'Order cancelled',
      null,
    ),
  ]) {
    test('$name reads as $headline', () {
      final played = animation();
      expect(played.orderStage, stage);
      expect(played.network, BullPaymentNetwork.exchange);
      expect(played.progress.steps, steps);
      expect(played.progress.completed, done);
      expect(played.phase, stage.phase);
      expect(
        played.progress.failedAt,
        stage.phase == BullPaymentPhase.failed ? done : null,
      );
      expect(played.status, _text(headline));
      expect(played.statusLine, _text(line));
    });
  }

  test('a late payout names your balance only when that is where it goes', () {
    final late = OrderMessage(code: 'PAYOUT_PROCESSING_DELAYED', message: '');
    final sell = _sell(
      payin: OrderPayinStatus.completed,
      payout: OrderPayoutStatus.inProgress,
    );
    final pay = _pay(
      payin: OrderPayinStatus.completed,
      payout: OrderPayoutStatus.inProgress,
      code: late.code,
    );
    expect(
      _play((sell as SellOrder).copyWith(message: late)).explanation,
      _text(labels.paymentOrderCreditDelayedDetails),
    );
    expect(
      _play(pay).explanation,
      _text(labels.paymentOrderPayoutDelayedDetails),
    );
  });

  test('a batched buy says when it leaves and can leave now', () {
    final waiting = _play(
      _buy(payout: OrderPayoutStatus.scheduled, scheduled: _batch),
    );
    expect(waiting.progress.completed, 2);
    expect(waiting.statusLine, TransactionPaymentText.scheduled(_batch));
    expect(
      waiting.explanation,
      _text(labels.paymentOrderInBatchInstantDetails),
    );
    // Its batch is leaving: too late to go before it.
    final leaving = _play(
      _buy(payout: OrderPayoutStatus.scheduled, scheduled: _now),
    );
    expect(leaving.explanation, _text(labels.paymentOrderInBatchDetails));
  });

  test('an order shows its fiat over its bitcoin', () {
    final buy = _play(_buy());
    expect(buy.fiatAmount, (value: 100, currency: 'CAD'));
    expect(buy.amountSat, 100000);
    expect(buy.amountIsFunded, isTrue);
    final sell = _play(_sell());
    expect(sell.fiatAmount, (value: 100, currency: 'CAD'));
    expect(sell.amountSat, 100000);
    expect(sell.amountIsFunded, isFalse);
  });

  group('a different amount', () {
    test('updates a sell', () {
      final animation = _play(
        _sell(
          payin: OrderPayinStatus.awaitingConfirmation,
          changed: PayinAmountChanged(
            requestedAmount: .00125,
            receivedAmount: .001,
          ),
        ),
      );
      expect(
        animation.explanation,
        const TransactionPaymentText.amountChanged(
          receivedSat: 100000,
          requestedSat: 125000,
          pay: false,
        ),
      );
    });

    test('that is larger never says a recipient gets less', () {
      final animation = _play(
        _pay(
          payin: OrderPayinStatus.awaitingConfirmation,
          changed: PayinAmountChanged(
            requestedAmount: .001,
            receivedAmount: .00125,
          ),
        ),
      );
      expect(
        animation.explanation,
        _text(labels.paymentOrderPaySentDetails('Bitcoin')),
      );
    });
  });

  group('with Payjoin', () {
    test('the order still names the payment', () {
      final setup = _play(
        _sell(),
        payjoin: senderSession(PayjoinStatus.requested),
      );
      expect(setup.title, isNotNull);
      expect(setup.orderStage, ExchangeOrderStage.payjoinSetup);
      expect(setup.payjoin, BullPayjoinTag.arranging);
      expect(setup.progress.steps, [
        'Payjoin setup',
        'Payjoin ready',
        'Sent',
        'Confirmed',
        'In your balance',
      ]);
      expect(setup.progress.completed, 0);
    });

    test('a failed one is a regular payment', () {
      final animation = _play(
        _pay(),
        payjoin: senderSession(PayjoinStatus.aborted),
      );
      expect(animation.orderStage, ExchangeOrderStage.sent);
      expect(animation.payjoin, isNull);
      expect(animation.progress.skippedAt, 1);
      expect(animation.progress.completed, 3);
      expect(
        animation.explanation,
        _text(labels.paymentOrderPayjoinFailedWaiting),
      );
    });

    test('a buy sent as one ends on it', () {
      final animation = _play(
        _buy(
          payout: OrderPayoutStatus.inProgress,
          txId: 'pj',
          payjoin: OrderPayjoinDetails(txid: 'pj'),
        ),
        payjoin: receiverSession(PayjoinStatus.completed, txId: 'pj'),
      );
      expect(animation.phase, BullPaymentPhase.success);
      expect(animation.payjoin, BullPayjoinTag.ready);
      expect(animation.progress.steps, [
        'Bought',
        'Payjoin setup',
        'Payjoin ready',
        'Sent',
      ]);
    });
  });

  test('an expired voucher is not asked to be claimed', () {
    TransactionPaymentText? details(DateTime expiresAt) => _play(
      _buy(
        method: OrderPaymentMethod.lnUrl,
        payout: OrderPayoutStatus.awaitingClaim,
      ).copyWith(lightningVoucherExpiresAt: expiresAt),
    ).explanation;
    expect(
      details(DateTime.utc(2100)),
      TransactionPaymentText.text(labels.paymentOrderAwaitingClaimDetails),
    );
    expect(
      details(DateTime.utc(2020)),
      TransactionPaymentText.text(labels.paymentOrderVoucherExpiredDetails),
    );
  });
}
