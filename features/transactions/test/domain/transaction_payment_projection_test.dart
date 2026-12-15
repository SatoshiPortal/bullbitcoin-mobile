import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/transaction_payment_projection.dart';
import 'package:transactions/src/domain/transaction_settlement.dart';
import 'package:transactions/generated/l10n/transactions_localizations_en.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/transaction_payment_animation.dart';

import '../presentation/animation_fixtures.dart';

void main() {
  test('a Lightning send shows the invoice rather than the lockup amount', () {
    const invoice =
        'lnbc10u1p59tufasp53yuqahahgct058zglxvhezp9nyz5fvt2kn2lsl6mg9qgsts8c72spp56hym2dpcyy0878h7q5h4t30cwclp9vd0tqpn4dns0a3mmspzkh9qdqqxqyp2xqcqz95rzjqg2n4jluz7ty6mn96krzje43zm7ylttjvcxcccg99tmm30s6lm4d6zzxeyqq28qqqqqqqqqqqqqqq9gq2y9qyysgqpmw883kkclyxpr2u8mg9pl47909yhtt83pjvt3qz3s9puyf39vdp4ar7zu47r4mfawkc2s99vm292udx9n3s5fnrjyngnsxkxn2l60qpn65s0t';
    final swap = Swap.lnSend(
      id: 'lightning',
      keyIndex: 0,
      type: SwapType.bitcoinToLightning,
      status: SwapStatus.completed,
      network: BitcoinNetwork.testnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'source',
      invoice: invoice,
      paymentAddress: 'lockup',
      paymentAmount: 1034,
      sendTxid: 'funding',
      fees: const SwapFees(lockupFee: 26, boltzFee: 35),
    );
    final transaction = Transaction(
      swap: swap,
      walletTransaction: walletTx(
        'funding',
        walletId: 'source',
      ).copyWith(amountSat: 1035, feeSat: 27),
    );
    final projected = TransactionPaymentProjection(transaction);
    expect(projected.signedActualAmountSat, -1000);
    expect(projected.feeGroups().map((group) => group.totalSat), [27, 35]);
    expect(projected.feeGroups().every((group) => !group.isEstimate), isTrue);
    expect(projected.recipientAddress(), isNull);
    final status = transactionPaymentAnimation(
      TransactionDetailsState(transaction: transaction),
      TransactionsLocalizationsEn(),
    );
    expect(status?.amountSat, 1000);

    final settled = TransactionPaymentProjection(
      transaction.copyWith(
        walletTransaction: transaction.walletTransaction?.copyWith(
          amountSat: 1034,
        ),
      ),
    );
    expect(settled.feeGroups().map((group) => group.totalSat), [27, 34]);
    expect(settled.feeGroups().last.lines, [(fee: DetailsFee.swap, sats: 34)]);

    final quote = TransactionPaymentProjection(
      Transaction(
        swap: (swap as LnSendSwap).copyWith(
          sendTxid: null,
          status: SwapStatus.pending,
        ),
      ),
    );
    expect(quote.amount?.magnitude, 1000);
    expect(quote.amount?.qualifier, DetailsQualifier.requested);
    expect(quote.feeGroups().map((group) => group.totalSat), [26, 35]);
    expect(quote.feeGroups().every((group) => group.isEstimate), isTrue);
  });

  test('a forward payout cannot stand in for an unidentified refund', () {
    final swap = Swap.chain(
      id: 'transfer',
      keyIndex: 0,
      type: SwapType.liquidToBitcoin,
      status: SwapStatus.refunded,
      network: LiquidNetwork.testnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'source',
      receiveWalletId: 'destination',
      paymentAddress: 'lockup',
      paymentAmount: 1800,
      receiveTxid: 'forward',
    ) as ChainSwap;
    final forward = walletTx(
      'forward',
      walletId: 'destination',
      incoming: true,
    ).copyWith(amountSat: 1700);
    for (final refundId in [null, '']) {
      final projected = TransactionPaymentProjection(
        Transaction(swap: swap.copyWith(refundTxid: refundId)),
        settlement: forward,
      );
      expect(projected.selectedLeg, TransactionPaymentLeg.refund);
      expect(projected.amount, isNull);
      expect(projected.signedActualAmountSat, isNull);
    }

    final withRefund = Transaction(swap: swap.copyWith(refundTxid: 'refund'));
    expect(withRefund.swapRefundNetwork, LiquidNetwork.testnet);
    expect(
      settlementTargetOf(withRefund),
      const TransactionSettlementTarget(
        walletId: 'source',
        txId: 'refund',
        isLiquid: true,
      ),
    );
  });

  test('a Lightning refund is unavailable until a wallet credit exists', () {
    final swap = Swap.lnSend(
      id: 'lightning',
      keyIndex: 0,
      type: SwapType.bitcoinToLightning,
      status: SwapStatus.refunded,
      network: BitcoinNetwork.testnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'source',
      invoice: 'invoice',
      paymentAddress: 'lockup',
      paymentAmount: 2000,
      refundTxid: 'refund',
    );
    final tx = Transaction(swap: swap);
    final missing = TransactionPaymentProjection(tx);
    expect(missing.selectedLeg, TransactionPaymentLeg.refund);
    expect(missing.amount, isNull);
    expect(missing.isEstimate, isFalse);
    final settled = TransactionPaymentProjection(
      tx,
      settlement: walletTx(
        'refund',
        walletId: 'source',
        incoming: true,
      ).copyWith(amountSat: 1711),
    );
    expect(settled.signedActualAmountSat, 1711);
    expect(settled.isEstimate, isFalse);
  });

  test('a Boltz external send uses the source debit, not the payout', () {
    final swap = Swap.chain(
      id: 'external',
      keyIndex: 0,
      type: SwapType.bitcoinToLiquid,
      status: SwapStatus.completed,
      network: BitcoinNetwork.testnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'source',
      paymentAddress: 'lockup',
      paymentAmount: 2000,
      sendTxid: 'payin',
      expectedOnchainAmount: 1800,
      fees: const SwapFees(claimFee: 25),
    );
    final quoted = TransactionPaymentProjection(Transaction(swap: swap));
    expect(quoted.selectedLeg, TransactionPaymentLeg.source);
    expect(quoted.amount?.magnitude, 2000);
    expect(quoted.amount?.sign, DetailsSign.debit);
    expect(quoted.isEstimate, isTrue);
    expect(quoted.signedActualAmountSat, isNull);
    final observed = TransactionPaymentProjection(
      Transaction(
        swap: swap,
        walletTransaction: walletTx(
          'payin',
          walletId: 'source',
        ).copyWith(amountSat: 1980),
      ),
    );
    expect(observed.signedActualAmountSat, -1980);
    expect(observed.isEstimate, isFalse);
  });

  for (final payout in [OrderSwapNetwork.liquid, OrderSwapNetwork.lightning]) {
    test('external order swap to $payout uses source funding', () {
      final swap = orderSwap(out: payout);
      final quoted = TransactionPaymentProjection(Transaction(orderSwap: swap));
      expect(quoted.selectedLeg, TransactionPaymentLeg.source);
      expect(quoted.amount?.magnitude, 1000);
      expect(quoted.amount?.sign, DetailsSign.debit);
      expect(quoted.isEstimate, isTrue);
      final observed = TransactionPaymentProjection(
        Transaction(
          orderSwap: swap,
          walletTransaction: walletTx(
            'payin',
            walletId: 'source',
          ).copyWith(amountSat: 1001),
        ),
      );
      expect(observed.signedActualAmountSat, -1001);
      expect(observed.isEstimate, isFalse);
    });
  }

  test('a matching payout credit outranks the quote, including known zero', () {
    final record = orderSwap(
      destinationWalletId: 'destination',
      payoutTxId: 'claim',
    );
    final credit = walletTx('claim', walletId: 'destination', incoming: true);
    final transaction = Transaction(orderSwap: record);
    final quoted = TransactionPaymentProjection(transaction);
    expect(quoted.isInternalTransfer, isTrue);
    expect(quoted.sourceDebitSat, 1000);
    expect(quoted.amount?.magnitude, 990);
    expect(quoted.isEstimate, isTrue);
    final observed = TransactionPaymentProjection(
      transaction,
      settlement: credit.copyWith(amountSat: 0),
    );
    expect(observed.selectedLeg, TransactionPaymentLeg.destination);
    expect(observed.signedActualAmountSat, 0);
    expect(observed.isEstimate, isFalse);
    final wrongWallet = TransactionPaymentProjection(
      transaction,
      settlement: credit.copyWith(walletId: 'source'),
    );
    expect(wrongWallet.signedActualAmountSat, isNull);
    expect(wrongWallet.amount?.magnitude, 990);
  });

  test('incoming order swap uses the observed credit without a source row', () {
    final record = orderSwap(
      input: OrderSwapNetwork.lightning,
      out: OrderSwapNetwork.bitcoin,
      sourceWalletId: null,
      destinationWalletId: 'destination',
      payoutTxId: 'claim',
    );
    final projected = TransactionPaymentProjection(
      Transaction(
        orderSwap: record,
        walletTransaction: walletTx(
          'claim',
          walletId: 'destination',
          incoming: true,
        ).copyWith(amountSat: 974),
      ),
    );
    expect(projected.amount?.sign, DetailsSign.credit);
    expect(projected.signedActualAmountSat, 974);
    expect(projected.isInternalTransfer, isFalse);
  });

  test('Payjoin sender splits the negotiated amount and own fee share', () {
    final session = senderSession(PayjoinStatus.proposed, txId: 'proposal');
    final wallet = walletTx('proposal').copyWith(amountSat: 49980, feeSat: 120);
    final projected = TransactionPaymentProjection(
      Transaction(payjoin: session, walletTransaction: wallet),
    );
    expect(projected.signedActualAmountSat, -50000);
    expect(projected.feeGroups().single.totalSat, 100);
    expect(projected.payjoinSenderDebitSat, 50100);
    final observed = TransactionPaymentProjection(
      Transaction(
        payjoin: senderSession(PayjoinStatus.completed, txId: 'proposal'),
      ),
      settlement: wallet,
    );
    expect(observed.signedActualAmountSat, -50000);
    expect(observed.feeGroups().single.totalSat, 100);
    final fallback = TransactionPaymentProjection(
      Transaction(
        payjoin: session,
        walletTransaction: wallet.copyWith(txId: 'original', feeSat: 60),
      ),
    );
    expect(fallback.signedActualAmountSat, -49980);
    expect(fallback.feeGroups().single.totalSat, 60);
    expect(fallback.payjoinSenderDebitSat, isNull);
  });

  test('Payjoin receiver sees observed net credit and contribution', () {
    final wallet = walletTx(
      'proposal',
      incoming: true,
    ).copyWith(amountSat: 49980);
    final transaction = Transaction(
      payjoin: receiverSession(PayjoinStatus.proposed, txId: 'proposal'),
      walletTransaction: wallet,
    );
    final projected = TransactionPaymentProjection(transaction);
    expect(projected.signedActualAmountSat, 49980);
    expect(projected.feeGroups().single.lines, [
      (fee: DetailsFee.payjoinContribution, sats: 20),
    ]);
    final observed = TransactionPaymentProjection(
      Transaction(
        payjoin: receiverSession(PayjoinStatus.completed, txId: 'proposal'),
      ),
      settlement: wallet,
    );
    expect(observed.signedActualAmountSat, 49980);
    expect(observed.feeGroups().single.totalSat, 20);
    final fallback = TransactionPaymentProjection(
      transaction.copyWith(
        walletTransaction: wallet.copyWith(txId: 'original'),
      ),
    );
    expect(fallback.signedActualAmountSat, 49980);
    expect(fallback.feeGroups(), isEmpty);
  });

  test('acceleration requires a funded, active, unsent Bitcoin payout', () {
    final eligible = buyOrder().copyWith(bitcoinAddress: 'destination');
    bool canAccelerate(BuyOrder order) =>
        TransactionPaymentProjection(Transaction(order: order))
            .canAccelerateBuy;
    expect(canAccelerate(eligible), isTrue);
    for (final order in [
      eligible.copyWith(payinStatus: OrderPayinStatus.awaitingPayment),
      eligible.copyWith(orderStatus: OrderStatus.expired),
      eligible.copyWith(orderStatus: OrderStatus.completed),
      eligible.copyWith(payoutStatus: OrderPayoutStatus.failed),
      eligible.copyWith(payoutStatus: OrderPayoutStatus.awaitingClaim),
      eligible.copyWith(bitcoinAddress: null),
      eligible.copyWith(payoutMethod: OrderPaymentMethod.liquid),
      eligible.copyWith(bitcoinTransactionId: 'broadcast'),
      eligible.copyWith(sentAt: DateTime.utc(2026)),
    ]) {
      expect(canAccelerate(order), isFalse, reason: order.toString());
    }
  });

  test(
    'order swap destination network uses payout chain and historical env',
    () {
      final btcToLiquid = Transaction(orderSwap: orderSwap());
      expect(btcToLiquid.orderSwapDestinationNetwork, LiquidNetwork.testnet);
      final liquidToBtc = Transaction(
        orderSwap: orderSwap(
          input: OrderSwapNetwork.liquid,
          out: OrderSwapNetwork.bitcoin,
          network: LiquidNetwork.mainnet,
        ),
      );
      expect(liquidToBtc.orderSwapDestinationNetwork, BitcoinNetwork.mainnet);
      final lightning = Transaction(
        orderSwap: orderSwap(out: OrderSwapNetwork.lightning),
        walletTransaction: walletTx('payin'),
      );
      expect(lightning.orderSwapDestinationAddress, isNull);
      expect(lightning.orderSwapDestinationNetwork, isNull);
      final unsupported = Transaction(
        orderSwap: orderSwap(network: BitcoinNetwork.signet),
      );
      expect(unsupported.orderSwapDestinationNetwork, isNull);
    },
  );
}
