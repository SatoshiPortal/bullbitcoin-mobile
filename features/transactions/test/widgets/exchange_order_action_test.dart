import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transactions/payment_status.dart';
import 'package:transactions/setup.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/transaction_details_model.dart';
import 'package:transactions/src/widgets/exchange_order_action.dart';
import 'package:transactions_pages/transactions_pages.dart';

import '../presentation/animation_fixtures.dart';

final _now = DateTime.utc(2026, 1, 1, 12);

void main() {
  late List<String> calls;
  setUp(() => calls = []);

  TransactionUiActions actions() => TransactionUiActions(
    openExchange: (_) {},
    openWalletHome: (_) {},
    openReceive: (_) {},
    openBuy: (_) {},
    refreshWallets: (_) async {},
    accelerateOrder: (_, _) => const SizedBox.shrink(),
    withdrawInstantly: (_, orderId) => calls.add('withdraw $orderId'),
    showReceipt: (_, order) => calls.add('receipt ${order.orderId}'),
    askAboutOrder: (_, draft) => calls.add('ask $draft'),
    accelerateWalletTransaction: (_, _) {},
    orderSwapUnderReview: (_) => const SizedBox.shrink(),
    addressViewer: (address, {required style, required color}) => Text(address),
  );

  Future<TransactionDetailsAction?> action(
    WidgetTester tester,
    Order order,
    ExchangeOrderStage stage,
  ) async {
    TransactionDetailsAction? action;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates:
            TransactionsLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) {
            action = withClock(
              Clock.fixed(_now),
              () => exchangeOrderAction(
                context,
                TransactionDetailsModel(
                  TransactionDetailsState(
                    transaction: Transaction(order: order),
                  ),
                ),
                stage: stage,
                actions: actions(),
              ),
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return action;
  }

  BuyOrder batched(DateTime leaves) =>
      buyOrder(payout: OrderPayoutStatus.scheduled)
          .copyWith(bitcoinAddress: 'bc1q', scheduledPayoutTime: leaves);

  testWidgets('a buy waiting for its batch can leave before it', (
    tester,
  ) async {
    final waiting = await action(
      tester,
      batched(_now.add(const Duration(hours: 1))),
      ExchangeOrderStage.inBatch,
    );
    expect(waiting?.kind, TransactionDetailsActionKind.instantWithdrawal);
    waiting?.onPressed?.call();
    expect(calls, ['withdraw buy']);

    expect(
      await action(tester, batched(_now), ExchangeOrderStage.inBatch),
      isNull,
    );
  });

  testWidgets('only a SINPE Móvil payment in colones has a receipt', (
    tester,
  ) async {
    final order = fiatOnlyPayOrder() as FiatPaymentOrder;
    final receipt = await action(tester, order, ExchangeOrderStage.done);
    expect(receipt?.kind, TransactionDetailsActionKind.viewReceipt);
    receipt?.onPressed?.call();
    expect(calls, ['receipt pay']);

    for (final other in [
      order.copyWith(payoutMethod: OrderPaymentMethod.ibanCrc),
      order.copyWith(payoutCurrency: 'USD'),
      buyOrder(),
      sellOrder(),
    ]) {
      expect(await action(tester, other, ExchangeOrderStage.done), isNull);
    }
  });

  testWidgets(
    'an order that stopped or waits for the user can be asked about',
    (tester) async {
      const asks = {
        ExchangeOrderStage.unconfirmed,
        ExchangeOrderStage.awaitingPayment,
        ExchangeOrderStage.awaitingClaim,
        ExchangeOrderStage.payoutDelayed,
        ExchangeOrderStage.payoutFailed,
        ExchangeOrderStage.paymentFailed,
        ExchangeOrderStage.expired,
        ExchangeOrderStage.cancelled,
      };
      for (final stage in ExchangeOrderStage.values) {
        final offered = await action(tester, sellOrder(), stage);
        expect(
          offered?.kind,
          asks.contains(stage)
              ? TransactionDetailsActionKind.askAboutOrder
              : null,
          reason: stage.name,
        );
      }
      (await action(
        tester,
        sellOrder(),
        ExchangeOrderStage.payoutFailed,
      ))?.onPressed?.call();
      expect(calls.single, endsWith(': 2'));
    },
  );
}
