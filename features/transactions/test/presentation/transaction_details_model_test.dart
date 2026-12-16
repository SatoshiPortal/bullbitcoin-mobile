import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/entities/wallet_transaction.dart';
import 'package:transactions/src/domain/transaction_payment_projection.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/transaction_details_model.dart';

import 'animation_fixtures.dart' show buyOrder, walletTx;

void main() {
  final createdAt = DateTime.utc(2026, 12, 1);
  final confirmedAt = DateTime.utc(2026, 12, 2);
  final transfer = Swap.chain(
    id: 'transfer',
    keyIndex: 0,
    type: SwapType.liquidToBitcoin,
    status: SwapStatus.completed,
    network: LiquidNetwork.mainnet,
    creationTime: createdAt,
    sendWalletId: 'source',
    receiveWalletId: 'destination',
    paymentAddress: 'lockup-address',
    paymentAmount: 100000,
    sendTxid: 'funding',
    receiveTxid: 'claim',
    expectedOnchainAmount: 100000,
    fees: const SwapFees(claimFee: 536),
  );

  test(
    'a settled transfer shows the destination credit from either wallet',
    () {
      final source = TransactionDetailsModel(
        TransactionDetailsState(
          transaction: Transaction(
            swap: transfer,
            walletTransaction: _tx(
              'source',
              'funding',
              100000,
              WalletTransactionDirection.outgoing,
            ),
          ),
          swapClaimedAmountSat: 99000,
        ),
      );
      final destination = TransactionDetailsModel(
        TransactionDetailsState(
          transaction: Transaction(
            swap: transfer,
            walletTransaction: _tx(
              'destination',
              'claim',
              99000,
              WalletTransactionDirection.incoming,
            ),
          ),
        ),
      );
      expect(source.title, DetailsTitle.transfer);
      expect(source.hero, destination.hero);
      expect(source.hero?.magnitude, 99000);
      expect(source.hero?.sign, DetailsSign.credit);
      expect(source.payment.sourceDebitSat, 100000);
      expect(destination.payment.sourceDebitSat, 100000);
    },
  );

  test(
    'a refund never presents the lockup or quote as the refunded credit',
    () {
      final refund =
          _tx(
            'source',
            'refund',
            99240,
            WalletTransactionDirection.incoming,
          ).copyWith(
            status: WalletTransactionStatus.confirmed,
            confirmationTime: confirmedAt,
          );
      final state = TransactionDetailsState(
        transaction: Transaction(
          swap: (transfer as ChainSwap).copyWith(
            status: SwapStatus.refunded,
            receiveTxid: null,
            refundTxid: 'refund',
          ),
        ),
      );
      final unavailable = TransactionDetailsModel(state);
      expect(unavailable.title, DetailsTitle.transferRefunded);
      expect(unavailable.hero, isNull);
      expect(unavailable.date, createdAt);
      final resolved = TransactionDetailsModel(
        state.copyWith(swapRefundTransaction: refund),
      );
      expect(resolved.hero?.magnitude, 99240);
      expect(resolved.hero?.sign, DetailsSign.credit);
      expect(resolved.hero?.qualifier, DetailsQualifier.refundCredit);
      expect(resolved.date, confirmedAt);
    },
  );

  test('refund fees and credit are distinct from the initial quote', () {
    final swap = (transfer as ChainSwap).copyWith(
      status: SwapStatus.refunded,
      refundTxid: 'refund',
      fees: const SwapFees(lockupFee: 160, refundFee: 600, claimFee: 536),
      expectedOnchainAmount: null,
    );
    final model = TransactionDetailsModel(
      TransactionDetailsState(transaction: Transaction(swap: swap)),
    );
    expect(model.payment.originalDestinationQuoteSat, 99464);
    final summary = model.payment.feeSummary();
    expect(summary?.lines, [
      (fee: DetailsFee.lockup, sats: 160),
      (fee: DetailsFee.refund, sats: 600),
    ]);
    expect(summary?.totalSat, 760);
    expect(model.hero, isNull);
  });

  test('the send network fee is distinct from a forward transfer fee', () {
    final swap = (transfer as ChainSwap).copyWith(
      fees: const SwapFees(
        lockupFee: 160,
        boltzFee: 252,
        serverNetworkFees: 100,
        claimFee: 184,
      ),
    );
    final model = TransactionDetailsModel(
      TransactionDetailsState(transaction: Transaction(swap: swap)),
    );
    final summary = model.payment.feeSummary();
    expect(summary?.lines, [
      (fee: DetailsFee.lockup, sats: 160),
      (fee: DetailsFee.claim, sats: 184),
      (fee: DetailsFee.server, sats: 100),
      (fee: DetailsFee.service, sats: 252),
    ]);
    expect(summary?.totalSat, 696);
  });

  for (final (type, sourceNetwork, destinationNetwork)
      in <(SwapType, Network, Network)>[
        (
          SwapType.bitcoinToLiquid,
          BitcoinNetwork.testnet,
          LiquidNetwork.testnet,
        ),
        (
          SwapType.liquidToBitcoin,
          LiquidNetwork.testnet,
          BitcoinNetwork.testnet,
        ),
      ]) {
    for (final (credit, adjustment) in [(970, 10), (980, 0), (985, -5)]) {
      test('$type reconciles fees to a $credit sat settlement', () {
        final swap = (transfer as ChainSwap).copyWith(
          type: type,
          network: sourceNetwork,
          paymentAmount: 1000,
          fees: const SwapFees(
            lockupFee: 16,
            claimFee: 10,
            serverNetworkFees: 4,
            boltzFee: 6,
          ),
        );
        final model = TransactionDetailsModel(
          TransactionDetailsState(
            transaction: Transaction(
              swap: swap,
              walletTransaction: walletTx(
                'funding',
                walletId: 'source',
              ).copyWith(network: sourceNetwork, feeSat: 17),
            ),
          ),
          settlement: walletTx(
            'claim',
            walletId: 'destination',
            incoming: true,
            confirmed: true,
          ).copyWith(network: destinationNetwork, amountSat: credit),
        );
        final payment = model.payment;
        final summary = payment.feeSummary();
        expect(payment.detailsSourceDebitSat, 1017);
        expect(payment.feeSettlementCreditSat, credit);
        expect(summary, isNotNull);
        expect(summary?.isEstimate, isFalse);
        expect(summary?.totalSat, 1017 - credit);
        expect(summary?.lines.map((line) => line.sats), [
          17,
          10,
          4,
          6,
          if (adjustment != 0) adjustment,
        ]);
      });
    }
  }

  test('a confirmed Liquid credit exposes a known network fee', () {
    final walletTx =
        _tx(
          'liquid',
          'liquid-credit',
          1000000,
          WalletTransactionDirection.incoming,
        ).copyWith(
          network: LiquidNetwork.testnet,
          status: WalletTransactionStatus.confirmed,
          feeSat: 26,
        );
    final model = TransactionDetailsModel(
      TransactionDetailsState(
        transaction: Transaction(walletTransaction: walletTx),
      ),
    );
    expect(model.hero?.sign, DetailsSign.credit);
    expect(model.payment.feeSummary()?.lines, [
      (fee: DetailsFee.transaction, sats: 26),
    ]);
  });

  test('an expired unfunded buy uses the unsigned fiat pay-in, not payout', () {
    final order = buyOrder().copyWith(
      orderStatus: OrderStatus.expired,
      payinStatus: OrderPayinStatus.awaitingPayment,
      payoutStatus: OrderPayoutStatus.notStarted,
    );
    final model = TransactionDetailsModel(
      TransactionDetailsState(transaction: Transaction(order: order)),
    );
    expect(model.title, DetailsTitle.bitcoinBuyExpired);
    expect(model.orderHeroLeg, DetailsOrderLeg.payin);
    expect(model.hero, (
      magnitude: 100,
      currency: 'CAD',
      sign: DetailsSign.none,
      qualifier: DetailsQualifier.notFundedExpired,
    ));
    expect(model.canAddNote, isFalse);
  });

  test('a pending debit has a neutral title and no invented date', () {
    final tx = _tx(
      'source',
      'pending',
      100016,
      WalletTransactionDirection.outgoing,
    );
    final model = TransactionDetailsModel(
      TransactionDetailsState(transaction: Transaction(walletTransaction: tx)),
    );
    expect(model.title, DetailsTitle.bitcoinPayment);
    expect(model.hero?.magnitude, 100016);
    expect(model.hero?.sign, DetailsSign.debit);
    expect(model.date, isNull);
    expect(model.canSpeedUp, isFalse);
    expect(model.canAddNote, isTrue);
  });
}

WalletTransaction _tx(
  String wallet,
  String id,
  int sats,
  WalletTransactionDirection direction,
) => WalletTransaction(
  walletId: wallet,
  network: BitcoinNetwork.mainnet,
  direction: direction,
  status: WalletTransactionStatus.pending,
  txId: id,
  amountSat: sats,
  feeSat: 16,
  vsize: 128,
  inputs: const [],
  outputs: const [],
  isRbf: false,
);
