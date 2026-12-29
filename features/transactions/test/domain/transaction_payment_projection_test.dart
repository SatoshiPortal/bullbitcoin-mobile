import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/transaction_payment_projection.dart';
import 'package:transactions/src/domain/transaction_settlement.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/transaction_details_model.dart';
import 'package:transactions/src/presentation/transaction_payment_animation.dart';

import '../presentation/animation_fixtures.dart';

void main() {
  group('the provider rate of a fee summary', () {
    ChainSwap chain({SwapFees? fees, bool recovered = false}) => Swap.chain(
      id: 'chain',
      keyIndex: 0,
      type: SwapType.bitcoinToLiquid,
      status: SwapStatus.pending,
      network: BitcoinNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'source',
      paymentAddress: 'lockup',
      paymentAmount: 100000,
      recovered: recovered,
      fees: fees,
    ) as ChainSwap;

    test('is the rate the swap carries when its service fee is listed', () {
      final summary = TransactionPaymentProjection(
        Transaction(
          swap: chain(
            fees: const SwapFees(
              lockupFee: 17,
              claimFee: 23,
              boltzPercent: 0.25,
            ),
          ),
        ),
      ).feeSummary();
      expect(summary?.lines, contains((fee: DetailsFee.service, sats: 250)));
      expect(summary?.serviceFeePercent, 0.25);
    });

    test('is unknown when the swap records a fee without a rate', () {
      final summary = TransactionPaymentProjection(
        Transaction(
          swap: chain(fees: const SwapFees(lockupFee: 17, boltzFee: 250)),
        ),
      ).feeSummary();
      expect(summary?.lines, contains((fee: DetailsFee.service, sats: 250)));
      expect(summary?.serviceFeePercent, isNull);
    });

    test('is not shown for a rescued swap or without a provider fee', () {
      expect(
        TransactionPaymentProjection(
          Transaction(
            swap: chain(
              recovered: true,
              fees: const SwapFees(boltzFee: 250, boltzPercent: 0.25),
            ),
          ),
        ).feeSummary()?.serviceFeePercent,
        isNull,
      );
      expect(
        TransactionPaymentProjection(
          Transaction(
            walletTransaction: walletTx(
              'plain',
              walletId: 'source',
            ).copyWith(amountSat: 1000, feeSat: 27),
          ),
        ).feeSummary()?.serviceFeePercent,
        isNull,
      );
    });
  });

  test('a Lightning send shows the invoice rather than the lockup amount', () {
    final swap = Swap.lnSend(
      id: 'lightning',
      keyIndex: 0,
      type: SwapType.bitcoinToLightning,
      status: SwapStatus.completed,
      network: BitcoinNetwork.testnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'source',
      invoice: thousandSatInvoice,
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
    expect(projected.feeSummary()?.totalSat, 62);
    expect(projected.feeSummary()?.isEstimate, isFalse);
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
    expect(settled.feeSummary()?.totalSat, 61);
    expect(settled.feeSummary()?.lines, [
      (fee: DetailsFee.lockup, sats: 27),
      (fee: DetailsFee.swap, sats: 34),
    ]);
    expect(settled.sourceDebitSat, 1034);
    expect(settled.lightningSendWalletDebitSat, 1061);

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
    expect(quote.feeSummary()?.totalSat, 61);
    expect(quote.feeSummary()?.isEstimate, isTrue);
    expect(quote.lightningSendWalletDebitSat, isNull);
  });

  test(
    'network fees use the wallet observation rather than adding the review',
    () {
      final payment = TransactionPaymentProjection(
        Transaction(walletTransaction: walletTx('send').copyWith(feeSat: 27)),
      );
      expect(payment.feeSummary(pendingFeeSat: 26)?.totalSat, 27);
      final waiting = TransactionPaymentProjection(null);
      expect(waiting.feeSummary(pendingFeeSat: 26)?.totalSat, 26);
    },
  );

  test(
    'an exchange swap adds the order fee and only the source network fee',
    () {
      final record = orderSwap(
        status: OrderSwapLocalStatus.completed,
        destinationWalletId: 'destination',
        payoutTxId: 'payout',
      );
      final source = TransactionPaymentProjection(
        Transaction(
          orderSwap: record,
          walletTransaction: walletTx(
            'payin',
            walletId: 'source',
          ).copyWith(feeSat: 17),
        ),
        settlement: walletTx(
          'payout',
          walletId: 'destination',
          incoming: true,
        ).copyWith(network: LiquidNetwork.testnet, amountSat: 990),
      );
      expect(source.signedActualAmountSat, 990);
      expect(source.detailsSourceDebitSat, 1017);
      expect(source.feeSummary()?.lines, [
        (fee: DetailsFee.transaction, sats: 17),
        (fee: DetailsFee.swap, sats: 10),
      ]);
      expect(source.feeSummary()?.totalSat, 27);
      expect(source.feeSummary()?.isEstimate, isFalse);

      final destination = TransactionPaymentProjection(
        Transaction(
          orderSwap: record,
          walletTransaction: walletTx(
            'payout',
            walletId: 'destination',
            incoming: true,
          ).copyWith(network: LiquidNetwork.testnet, feeSat: 25),
        ),
      );
      expect(destination.feeSummary()?.totalSat, 10);

      final quoted = TransactionPaymentProjection(
        Transaction(orderSwap: orderSwap()),
      );
      expect(quoted.feeSummary()?.totalSat, 10);
      expect(quoted.feeSummary()?.isEstimate, isTrue);
    },
  );

  test('an exchange transfer cannot show a debit without a funding fee', () {
    final payment = TransactionPaymentProjection(
      Transaction(orderSwap: orderSwap(destinationWalletId: 'destination')),
    );
    expect(payment.sourceDebitSat, 1000);
    expect(payment.detailsSourceDebitSat, isNull);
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

  test('an external on-chain order swap uses source funding', () {
    final swap = orderSwap(out: OrderSwapNetwork.liquid);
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

  test(
    'an external Lightning order swap shows the invoice on both screens',
    () {
      final record = orderSwap(
        out: OrderSwapNetwork.lightning,
        status: OrderSwapLocalStatus.completed,
      );
      final state = TransactionDetailsState(
        transaction: Transaction(
          orderSwap: record,
          walletTransaction: walletTx(
            'payin',
            walletId: 'source',
          ).copyWith(amountSat: 1001, feeSat: 17),
        ),
      );
      final model = TransactionDetailsModel(state);
      final status = transactionPaymentAnimation(
        state,
        TransactionsLocalizationsEn(),
      );
      expect(status?.amountSat, 990);
      expect(model.hero?.magnitude, status?.amountSat);
      expect(model.hero?.sign, DetailsSign.debit);
      expect(model.payment.signedActualAmountSat, -990);
      expect(model.payment.feeSummary()?.lines, [
        (fee: DetailsFee.transaction, sats: 17),
        (fee: DetailsFee.swap, sats: 11),
      ]);

      final pending = TransactionPaymentProjection(
        Transaction(orderSwap: orderSwap(out: OrderSwapNetwork.lightning)),
      );
      expect(pending.amount?.magnitude, 990);
      expect(pending.amount?.qualifier, DetailsQualifier.requested);
    },
  );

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
    expect(projected.feeSummary()?.totalSat, 100);
    expect(projected.payjoinSenderDebitSat, 50100);
    final observed = TransactionPaymentProjection(
      Transaction(
        payjoin: senderSession(PayjoinStatus.completed, txId: 'proposal'),
      ),
      settlement: wallet,
    );
    expect(observed.signedActualAmountSat, -50000);
    expect(observed.feeSummary()?.totalSat, 100);
    final fallback = TransactionPaymentProjection(
      Transaction(
        payjoin: session,
        walletTransaction: wallet.copyWith(txId: 'original', feeSat: 60),
      ),
    );
    expect(fallback.signedActualAmountSat, -49980);
    expect(fallback.feeSummary()?.totalSat, 60);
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
    expect(projected.feeSummary()?.lines, [
      (fee: DetailsFee.payjoinContribution, sats: 20),
    ]);
    final observed = TransactionPaymentProjection(
      Transaction(
        payjoin: receiverSession(PayjoinStatus.completed, txId: 'proposal'),
      ),
      settlement: wallet,
    );
    expect(observed.signedActualAmountSat, 49980);
    expect(observed.feeSummary()?.totalSat, 20);
    final fallback = TransactionPaymentProjection(
      transaction.copyWith(
        walletTransaction: wallet.copyWith(txId: 'original'),
      ),
    );
    expect(fallback.signedActualAmountSat, 49980);
    expect(fallback.feeSummary(), isNull);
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
