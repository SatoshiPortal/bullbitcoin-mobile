import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:transactions/src/presentation/transaction_details_model.dart';
import 'package:transactions/testing.dart';

import 'animation_fixtures.dart';

TransactionDetailsState state(Transaction? transaction) =>
    TransactionDetailsState(transaction: transaction);

LnSendSwap lnSend() => Swap.lnSend(
  id: 'send',
  keyIndex: 0,
  type: SwapType.bitcoinToLightning,
  status: SwapStatus.paid,
  network: BitcoinNetwork.mainnet,
  creationTime: DateTime.utc(2026),
  sendWalletId: 'wallet',
  invoice: thousandSatInvoice,
  paymentAddress: 'address',
  paymentAmount: 1034,
  sendTxid: 'lockup',
) as LnSendSwap;

ChainSwap chain({
  SwapStatus status = SwapStatus.completed,
  String? receiveWalletId,
  String? receiveTxid,
  String? sendTxid = 'lockup',
  SwapFees? fees,
}) => Swap.chain(
  id: 'chain',
  keyIndex: 0,
  type: SwapType.bitcoinToLiquid,
  status: status,
  network: BitcoinNetwork.testnet,
  creationTime: DateTime.utc(2026),
  sendWalletId: 'source',
  receiveWalletId: receiveWalletId,
  paymentAddress: 'address',
  paymentAmount: 1000,
  sendTxid: sendTxid,
  receiveTxid: receiveTxid,
  fees: fees,
) as ChainSwap;

void main() {
  final labels = TransactionsLocalizationsEn();

  void expectActualAmount(
    TransactionDetailsState state,
    int signedSats, {
    WalletTransaction? settlement,
  }) {
    final details = TransactionDetailsModel(state, settlement: settlement);
    final status = transactionPaymentAnimation(
      state,
      labels,
      settlement: settlement,
    );
    expect(details.payment.signedActualAmountSat, signedSats);
    expect(status?.amountSat, signedSats.abs());
    expect(status?.amountQualifier, isNull);
  }

  group('settlement amounts', () {
    test('order swap prefers a linked or observed payout over its quote', () {
      final tx = Transaction(
        orderSwap: orderSwap(
          status: OrderSwapLocalStatus.completed,
          destinationWalletId: 'destination',
          payoutTxId: 'payout',
        ),
      );
      final payout = walletTx(
        'payout',
        walletId: 'destination',
        incoming: true,
        confirmed: true,
      ).copyWith(amountSat: 975);
      final quoted = transactionPaymentAnimation(
        state(tx),
        labels,
        settlement: payout.copyWith(walletId: 'source'),
      );
      expect(quoted?.amountSat, 990);
      expect(
        quoted?.amountQualifier,
        const TransactionPaymentText.word(
          TransactionPaymentWord.amountExpectedCredit,
        ),
      );
      final completedWithoutCredit = transactionPaymentAnimation(
        state(tx),
        labels,
        settlement: walletTx(
          'payout',
          walletId: 'destination',
          confirmed: true,
        ),
      );
      expect(completedWithoutCredit?.phase, BullPaymentPhase.success);
      expect(
        completedWithoutCredit?.amountQualifier,
        const TransactionPaymentText.word(
          TransactionPaymentWord.amountExpectedCredit,
        ),
      );
      expectActualAmount(state(tx.copyWith(walletTransaction: payout)), 975);
      expectActualAmount(
        state(tx),
        974,
        settlement: payout.copyWith(amountSat: 974),
      );
      expectActualAmount(
        state(tx),
        0,
        settlement: payout.copyWith(amountSat: 0),
      );
    });

    test('Boltz prefers the resolved claim before the observer emits', () {
      final tx = Transaction(
        swap: chain(
          receiveWalletId: 'receiver',
          receiveTxid: 'claim',
          fees: const SwapFees(claimFee: 10),
        ),
      );
      final quoted = transactionPaymentAnimation(state(tx), labels);
      expect(quoted?.amountSat, 990);
      final resolved = state(tx).copyWith(swapClaimedAmountSat: 978);
      expectActualAmount(resolved, 978);
      expectActualAmount(
        resolved,
        976,
        settlement: walletTx(
          'claim',
          incoming: true,
          walletId: 'receiver',
        ).copyWith(amountSat: 976),
      );
    });

    test('Payjoin receiver prefers net credit over the requested amount', () {
      final tx = Transaction(
        payjoin: receiverSession(PayjoinStatus.completed, txId: 'pj'),
      );
      final credit = walletTx('pj', incoming: true).copyWith(amountSat: 49980);
      final quoted = transactionPaymentAnimation(state(tx), labels);
      expect(quoted?.amountSat, 50000);
      expect(quoted?.amountQualifier, isNull);
      expectActualAmount(state(tx.copyWith(walletTransaction: credit)), 49980);
      expectActualAmount(state(tx), 49980, settlement: credit);
    });

    test('external swaps match the actual source debit shown in Details', () {
      for (final tx in [
        Transaction(orderSwap: orderSwap()),
        Transaction(swap: chain(sendTxid: 'payin')),
      ]) {
        final quoted = transactionPaymentAnimation(state(tx), labels);
        expect(quoted?.amountSat, 1000);
        expect(
          quoted?.amountQualifier,
          tx.swap == null
              ? const TransactionPaymentText.word(
                  TransactionPaymentWord.amountRequested,
                )
              : isNull,
        );
        expectActualAmount(
          state(
            tx.copyWith(
              walletTransaction: walletTx(
                'payin',
                walletId: 'source',
              ).copyWith(amountSat: 1009),
            ),
          ),
          -1009,
        );
      }
    });

    test('Payjoin sender matches the negotiated debit shown in Details', () {
      final proposal = walletTx('pj').copyWith(amountSat: 49980, feeSat: 120);
      final tx = Transaction(
        payjoin: senderSession(PayjoinStatus.completed, txId: 'pj'),
      );
      expectActualAmount(
        state(tx.copyWith(walletTransaction: proposal)),
        -50000,
      );
      expectActualAmount(state(tx), -50000, settlement: proposal);
      expectActualAmount(
        state(
          Transaction(
            payjoin: senderSession(PayjoinStatus.aborted),
            walletTransaction: proposal.copyWith(txId: 'original', feeSat: 60),
          ),
        ),
        -49980,
      );
    });
  });

  for (final currency in ['BTC', 'LBTC', 'L-BTC']) {
    test('Details and Status convert a $currency order amount to sats', () {
      final order = fiatOnlyPayOrder().copyWith(
        payoutAmount: 0.001,
        payoutCurrency: currency,
        payoutMethod: currency == 'BTC'
            ? OrderPaymentMethod.bitcoin
            : OrderPaymentMethod.liquid,
      );
      final transactionState = state(Transaction(order: order));
      final details = TransactionDetailsModel(transactionState);
      final status = transactionPaymentAnimation(transactionState, labels);

      expect(details.hero?.currency, 'sats');
      expect(details.hero?.magnitude, 100000);
      expect(status?.amountSat, 100000);
    });
  }

  group('direct wallet transaction', () {
    test('an unresolved wallet amount is omitted from the payment scene', () {
      final wallet = walletTx('tx').copyWith(amountSat: 0);
      final animation = transactionPaymentAnimation(
        state(Transaction(walletTransaction: wallet)),
        labels,
      );
      expect(animation?.amountSat, isNull);
      expect(wallet.amountSat, 0);
    });

    test('send waits for its confirmation, then succeeds', () {
      final pending = transactionPaymentAnimation(
        state(Transaction(walletTransaction: walletTx('tx'))),
        labels,
      )!;
      expect(pending.network, BullPaymentNetwork.bitcoin);
      expect(pending.direction, BullPaymentDirection.outgoing);
      expect(pending.phase, BullPaymentPhase.sending);
      expect(pending.progress.steps, ['Sending', 'Sent', 'Confirmed']);
      expect(pending.progress.completed, 1);
      expect(pending.progress.currentState, BullPaymentStepState.broadcast);
      expect(pending.progress.sentStep, 1);
      expect(pending.progress.hasReachedSent, isTrue);
      expect(pending.amountSat, 1000);
      expect(
        pending.status,
        const TransactionPaymentText.word(TransactionPaymentWord.paymentSent),
      );

      final confirmed = transactionPaymentAnimation(
        state(Transaction(walletTransaction: walletTx('tx', confirmed: true))),
        labels,
      )!;
      expect(confirmed.phase, BullPaymentPhase.success);
      expect(
        confirmed.status,
        const TransactionPaymentText.word(
          TransactionPaymentWord.paymentConfirmed,
        ),
      );
    });

    for (final (incoming, confirmed, headline, explanation) in [
      (
        false,
        false,
        TransactionPaymentWord.paymentSent,
        TransactionPaymentChainWord.paymentSentDetails,
      ),
      (
        false,
        true,
        TransactionPaymentWord.paymentConfirmed,
        TransactionPaymentChainWord.directConfirmed,
      ),
      (
        true,
        false,
        TransactionPaymentWord.paymentIncoming,
        TransactionPaymentChainWord.paymentIncomingDetails,
      ),
      (
        true,
        true,
        TransactionPaymentWord.paymentReceived,
        TransactionPaymentChainWord.paymentReceivedDetails,
      ),
    ]) {
      test('Liquid reads as Bitcoin does: incoming $incoming, '
          'confirmed $confirmed', () {
        TransactionPaymentAnimation animate({required bool liquid}) =>
            transactionPaymentAnimation(
              state(
                Transaction(
                  walletTransaction: walletTx(
                    'tx',
                    incoming: incoming,
                    confirmed: confirmed,
                    liquid: liquid,
                  ),
                ),
              ),
              labels,
            )!;
        final bitcoin = animate(liquid: false), liquid = animate(liquid: true);
        expect(liquid.network, BullPaymentNetwork.liquid);
        expect(liquid.progress, bitcoin.progress);
        expect(liquid.phase, bitcoin.phase);
        expect(liquid.direction, bitcoin.direction);
        expect(liquid.status, TransactionPaymentText.word(headline));
        expect(
          liquid.explanation,
          TransactionPaymentText.on(BullPaymentNetwork.liquid, explanation),
        );
        expect(
          bitcoin.explanation,
          TransactionPaymentText.on(BullPaymentNetwork.bitcoin, explanation),
        );
      });
    }

    for (final liquid in [false, true]) {
      for (final (broadcast, late, headline, explanation) in [
        (
          false,
          false,
          TransactionPaymentWord.sendingPayment,
          const TransactionPaymentText.word(
            TransactionPaymentWord.sendingPaymentDetails,
          ),
        ),
        (
          true,
          false,
          TransactionPaymentWord.paymentSent,
          TransactionPaymentText.on(
            liquid ? BullPaymentNetwork.liquid : BullPaymentNetwork.bitcoin,
            TransactionPaymentChainWord.paymentSentDetails,
          ),
        ),
        (
          true,
          true,
          TransactionPaymentWord.paymentSent,
          const TransactionPaymentText.word(
            TransactionPaymentWord.paymentSentLate,
          ),
        ),
      ]) {
        test('a send the wallet does not list yet: broadcast $broadcast, '
            'late $late, liquid $liquid', () {
          final animation = pendingSendAnimation(
            labels,
            isLiquid: liquid,
            broadcast: broadcast,
            late: late,
            amountSat: 1000,
          );
          expect(animation.progress.hasReachedSent, broadcast);
          expect(animation.amountSat, 1000);
          expect(animation.status, TransactionPaymentText.word(headline));
          expect(animation.explanation, explanation);
        });
      }
    }

    test('receive is detected, then confirmed', () {
      final pending = transactionPaymentAnimation(
        state(Transaction(walletTransaction: walletTx('tx', incoming: true))),
        labels,
      )!;
      expect(pending.direction, BullPaymentDirection.incoming);
      // The receive flow's own wording, so a status reads the same everywhere.
      expect(pending.progress.steps, ['Incoming', 'Confirmed']);
      final fr = transactionPaymentAnimation(
        state(Transaction(walletTransaction: walletTx('tx', incoming: true))),
        TransactionsLocalizationsFr(),
      )!;
      expect(fr.progress.steps, ['Entrant', 'Confirmé']);
      expect(pending.progress.completed, 0);
      expect(pending.progress.sentStep, 0);
      expect(pending.progress.hasReachedSent, isTrue);
      expect(pending.amountSat, 1000);
      expect(pending.phase, BullPaymentPhase.sending);
      final confirmed = transactionPaymentAnimation(
        state(
          Transaction(
            walletTransaction: walletTx('tx', incoming: true, confirmed: true),
          ),
        ),
        labels,
      )!;
      expect(confirmed.phase, BullPaymentPhase.success);
    });
  });

  group('Boltz swaps', () {
    final lnReceive = Swap.lnReceive(
      id: 'ln',
      keyIndex: 0,
      type: SwapType.lightningToBitcoin,
      status: SwapStatus.completed,
      network: BitcoinNetwork.testnet,
      creationTime: DateTime.utc(2026),
      receiveWalletId: 'wallet',
      invoice: 'lnbc',
      receiveTxid: 'claim',
    ) as LnReceiveSwap;

    test('Lightning receive is complete once its claim is broadcast', () {
      final transaction = Transaction(swap: lnReceive);
      final unconfirmed = transactionPaymentAnimation(
        state(transaction),
        labels,
        settlement: walletTx('claim', incoming: true),
      )!;
      expect(unconfirmed.network, BullPaymentNetwork.lightning);
      expect(unconfirmed.direction, BullPaymentDirection.incoming);
      expect(unconfirmed.progress.steps, ['Boltz lockup', 'Claim broadcast']);
      expect(unconfirmed.progress.completed, 1);
      expect(unconfirmed.route, [
        BullPaymentNetwork.lightning,
        BullPaymentNetwork.bitcoin,
      ]);
      expect(unconfirmed.phase, BullPaymentPhase.success);
      expectActualAmount(
        state(
          transaction.copyWith(
            walletTransaction: walletTx('claim', incoming: true),
          ),
        ),
        1000,
      );

      final unobserved = transactionPaymentAnimation(
        state(transaction),
        labels,
      )!;
      expect(unobserved.progress.completed, 1);
      expect(unobserved.phase, BullPaymentPhase.success);
    });

    test('Lightning send is a four status Lightning payment', () {
      final transaction = Transaction(swap: lnSend());
      final animation = transactionPaymentAnimation(
        state(transaction),
        labels,
      )!;
      expect(animation.network, BullPaymentNetwork.lightning);
      expect(animation.progress.sentStep, isNull);
      expect(animation.amountSat, 1000);
      expect(
        animation.amountSat,
        TransactionDetailsModel(state(transaction)).hero?.magnitude,
      );
      expect(animation.direction, BullPaymentDirection.outgoing);
      expect(animation.progress.steps, [
        'Sending lockup',
        'Lockup sent',
        'Invoice paid',
        'Completed',
      ]);
    });

    test(
      'a restored Lightning send does not show its lockup as the invoice',
      () {
        final transaction = Transaction(
          swap: lnSend().copyWith(invoice: '', recovered: true),
        );
        final details = TransactionDetailsModel(state(transaction));
        final status = transactionPaymentAnimation(state(transaction), labels);
        expect(details.hero, isNull);
        expect(status, isNotNull);
        expect(status?.amountSat, isNull);
        expect(status?.amountQualifier, isNull);
      },
    );

    test('a chain swap to an app wallet ends on the observed claim', () {
      final transaction = Transaction(
        swap: chain(
          receiveWalletId: 'receiver',
          receiveTxid: 'claim',
          fees: const SwapFees(claimFee: 10),
        ),
      );
      final waiting = transactionPaymentAnimation(state(transaction), labels)!;
      expect(waiting.progress.steps.last, 'Confirmed');
      expect(waiting.phase, BullPaymentPhase.sending);
      expect(waiting.amountSat, 990);
      expect(waiting.direction, BullPaymentDirection.outgoing);
      final done = transactionPaymentAnimation(
        state(transaction),
        labels,
        settlement: walletTx(
          'claim',
          confirmed: true,
          walletId: 'receiver',
          incoming: true,
        ).copyWith(amountSat: 985),
      )!;
      expect(done.phase, BullPaymentPhase.success);
      expect(done.amountSat, 985);
      expect(done.amountQualifier, isNull);
    });

    test('an internal transfer does not guess its destination credit', () {
      final animation = transactionPaymentAnimation(
        state(Transaction(swap: chain(receiveWalletId: 'receiver'))),
        labels,
      );
      expect(animation?.amountSat, isNull);
    });

    test('a chain swap with no funding broadcast stays on the lockup send', () {
      // The confirmation now hands off as soon as the swap id exists, before
      // any funding txid: the status must say the lockup is still being sent,
      // never that it was broadcast.
      final animation = transactionPaymentAnimation(
        state(
          Transaction(swap: chain(status: SwapStatus.pending, sendTxid: null)),
        ),
        labels,
      )!;
      expect(animation.phase, BullPaymentPhase.sending);
      expect(animation.progress.completed, 0);
      expect(
        animation.explanation,
        const TransactionPaymentText.word(TransactionPaymentWord.swapSending),
      );
    });

    test('a refundable swap holds its refund and stays recoverable', () {
      final transaction = Transaction(
        swap: chain(status: SwapStatus.refundable),
      );
      final animation = transactionPaymentAnimation(
        state(transaction),
        labels,
      )!;
      expect(animation.progress.refund, BullPaymentRefund.available);
      expect(
        animation.status,
        const TransactionPaymentText.word(TransactionPaymentWord.paymentFailed),
      );
      expect(animation.progress.steps, [
        'Sending lockup',
        'Lockup sent',
        'Failed',
        'Refund in progress',
        'Refunded',
      ]);
    });

    test('a swap being refunded hides the amount it meant to pay', () {
      final refundable = chain(
        status: SwapStatus.refundable,
        receiveWalletId: 'receiver',
        fees: const SwapFees(claimFee: 10),
      );
      for (final swap in <Swap>[
        refundable,
        refundable.copyWith(receiveWalletId: null),
        lnSend().copyWith(status: SwapStatus.failed),
      ]) {
        final animation = transactionPaymentAnimation(
          state(Transaction(swap: swap)),
          labels,
        )!;
        expect(animation.progress.refund, BullPaymentRefund.available);
        expect(animation.amountSat, isNull);
      }
    });

    for (final (pending, explanation) in [
      (null, TransactionPaymentWord.fundsNeverLeft),
      ('raw', TransactionPaymentWord.checkingPaymentDetails),
    ]) {
      test('an expired send with lockup $pending says $explanation', () {
        final animation = transactionPaymentAnimation(
          state(
            Transaction(
              swap: lnSend().copyWith(
                status: SwapStatus.expired,
                sendTxid: null,
                pendingLockupTx: pending,
              ),
            ),
          ),
          labels,
        )!;
        expect(animation.explanation, TransactionPaymentText.word(explanation));
      });

      test('an expired own swap with lockup $pending is worded alike', () {
        final animation = transactionPaymentAnimation(
          state(
            Transaction(
              swap: chain(receiveWalletId: 'receiver').copyWith(
                status: SwapStatus.expired,
                sendTxid: null,
                pendingLockupTx: pending,
              ),
            ),
          ),
          labels,
        )!;
        expect(
          animation.explanation,
          TransactionPaymentText.word(
            pending == null
                ? explanation
                : TransactionPaymentWord.checkingSwapDetails,
          ),
        );
      });
    }

    test('only a matched source-wallet credit is shown as a refund', () {
      final transaction = Transaction(
        swap: chain(
          status: SwapStatus.refunded,
          receiveWalletId: 'receiver',
        ).copyWith(refundTxid: 'refund'),
      );
      final credit = walletTx(
        'refund',
        walletId: 'source',
        incoming: true,
      ).copyWith(amountSat: 947);
      final stale = state(
        transaction,
      ).copyWith(swapRefundTransaction: credit.copyWith(walletId: 'receiver'));
      expect(
        transactionPaymentAnimation(stale, labels)?.refundCreditSat,
        isNull,
      );
      expect(
        transactionPaymentAnimation(
          stale,
          labels,
          settlement: credit,
        )?.refundCreditSat,
        947,
      );
      expect(
        transactionPaymentAnimation(
          state(transaction).copyWith(swapRefundTransaction: credit),
          labels,
          settlement: credit.copyWith(amountSat: 948),
        )?.refundCreditSat,
        947,
      );
    });
  });

  group('Payjoin', () {
    test('a zero Payjoin amount does not show a payment value', () {
      final animation = transactionPaymentAnimation(
        state(
          Transaction(
            payjoin: receiverSession(PayjoinStatus.requested, amountSat: 0),
          ),
        ),
        labels,
      );
      expect(animation?.amountSat, isNull);
    });

    test('an aborted send skips the proposal and settles on the original', () {
      final transaction = Transaction(
        payjoin: senderSession(PayjoinStatus.aborted),
      );
      final animation = transactionPaymentAnimation(
        state(transaction),
        labels,
        settlement: walletTx('original', confirmed: true),
      )!;
      expect(animation.progress.skippedAt, 1);
      expect(animation.phase, BullPaymentPhase.success);
      expect(
        settlementTargetOf(transaction),
        const TransactionSettlementTarget(walletId: 'wallet', txId: 'original'),
      );
    });

    for (final (name, session, settled, steps, tag, headline, explanation) in [
      (
        'requested send',
        senderSession(PayjoinStatus.requested),
        false,
        ['Payjoin setup', 'Payjoin ready', 'Sent', 'Confirmed'],
        BullPayjoinTag.arranging,
        TransactionPaymentWord.sendingPayment,
        const TransactionPaymentText.word(
          TransactionPaymentWord.payjoinSendSetup,
        ),
      ),
      (
        'proposed send',
        senderSession(PayjoinStatus.proposed),
        false,
        ['Payjoin setup', 'Payjoin ready', 'Sent', 'Confirmed'],
        BullPayjoinTag.ready,
        TransactionPaymentWord.sendingPayment,
        const TransactionPaymentText.word(
          TransactionPaymentWord.payjoinSendReady,
        ),
      ),
      (
        'paused send',
        senderSession(
          PayjoinStatus.proposed,
          spendFailure: const PayjoinSpendBlockedFailure(),
        ),
        false,
        ['Payjoin setup', 'Paused', 'Sent', 'Confirmed'],
        BullPayjoinTag.arranging,
        TransactionPaymentWord.paymentPaused,
        const TransactionPaymentText.word(
          TransactionPaymentWord.paymentPausedDetails,
        ),
      ),
      (
        'expired send',
        senderSession(PayjoinStatus.expired),
        false,
        ['Payjoin setup', 'Payjoin ready', 'Sent', 'Confirmed'],
        BullPayjoinTag.arranging,
        TransactionPaymentWord.payjoinExpired,
        const TransactionPaymentText.word(
          TransactionPaymentWord.payjoinSendExpired,
        ),
      ),
      (
        'completed send',
        senderSession(PayjoinStatus.completed, txId: 'pj'),
        false,
        ['Payjoin setup', 'Payjoin ready', 'Sent', 'Confirmed'],
        BullPayjoinTag.ready,
        TransactionPaymentWord.paymentSent,
        const TransactionPaymentText.on(
          BullPaymentNetwork.bitcoin,
          TransactionPaymentChainWord.paymentSentDetails,
        ),
      ),
      (
        'confirmed send',
        senderSession(PayjoinStatus.completed, txId: 'pj'),
        true,
        ['Payjoin setup', 'Payjoin ready', 'Sent', 'Confirmed'],
        BullPayjoinTag.ready,
        TransactionPaymentWord.paymentConfirmed,
        const TransactionPaymentText.on(
          BullPaymentNetwork.bitcoin,
          TransactionPaymentChainWord.directConfirmed,
        ),
      ),
      (
        'aborted send',
        senderSession(PayjoinStatus.aborted),
        false,
        ['Payjoin setup', 'Payjoin failed', 'Sent', 'Confirmed'],
        null,
        TransactionPaymentWord.paymentSent,
        const TransactionPaymentText.word(
          TransactionPaymentWord.payjoinSendFailed,
        ),
      ),
      (
        'requested receive',
        receiverSession(PayjoinStatus.requested),
        false,
        ['Payjoin setup', 'Payjoin ready', 'Incoming', 'Confirmed'],
        BullPayjoinTag.arranging,
        TransactionPaymentWord.receivingPayment,
        const TransactionPaymentText.word(
          TransactionPaymentWord.payjoinReceiveSetup,
        ),
      ),
      (
        'proposed receive',
        receiverSession(PayjoinStatus.proposed),
        false,
        ['Payjoin setup', 'Payjoin ready', 'Incoming', 'Confirmed'],
        BullPayjoinTag.ready,
        TransactionPaymentWord.receivingPayment,
        const TransactionPaymentText.word(
          TransactionPaymentWord.payjoinReceiveReady,
        ),
      ),
      (
        'aborted receive',
        receiverSession(PayjoinStatus.aborted),
        false,
        ['Payjoin setup', 'Payjoin failed', 'Incoming', 'Confirmed'],
        null,
        TransactionPaymentWord.paymentIncoming,
        const TransactionPaymentText.word(
          TransactionPaymentWord.payjoinReceiveFailed,
        ),
      ),
      (
        'confirmed receive',
        receiverSession(PayjoinStatus.completed, txId: 'pj'),
        true,
        ['Payjoin setup', 'Payjoin ready', 'Incoming', 'Confirmed'],
        BullPayjoinTag.ready,
        TransactionPaymentWord.paymentReceived,
        const TransactionPaymentText.on(
          BullPaymentNetwork.bitcoin,
          TransactionPaymentChainWord.paymentReceivedDetails,
        ),
      ),
    ]) {
      test('a $name reads as a Bitcoin payment', () {
        final incoming = session is PayjoinReceiverSession;
        final animation = transactionPaymentAnimation(
          state(Transaction(payjoin: session)),
          labels,
          settlement: settled
              ? walletTx('pj', incoming: incoming, confirmed: true)
              : null,
        )!;
        expect(animation.network, BullPaymentNetwork.bitcoin);
        expect(
          animation.direction,
          incoming
              ? BullPaymentDirection.incoming
              : BullPaymentDirection.outgoing,
        );
        expect(
          animation.phase,
          settled ? BullPaymentPhase.success : BullPaymentPhase.sending,
        );
        expect(animation.progress.steps, steps);
        expect(animation.payjoin, tag);
        expect(animation.amountQualifier, isNull);
        expect(animation.status, TransactionPaymentText.word(headline));
        expect(animation.explanation, explanation);
      });
    }

    for (final hasOriginal in [true, false]) {
      test('an expired receive only offers a payment it holds: '
          '$hasOriginal', () {
        final animation = transactionPaymentAnimation(
          state(
            Transaction(
              payjoin: receiverSession(
                PayjoinStatus.expired,
                hasOriginal: hasOriginal,
              ),
            ),
          ),
          labels,
        );
        expect(animation?.progress.currentState, BullPaymentStepState.held);
        expect(
          animation?.explanation,
          TransactionPaymentText.word(
            hasOriginal
                ? TransactionPaymentWord.payjoinReceiveExpired
                : TransactionPaymentWord.payjoinReceiveNoPayment,
          ),
        );
      });
    }

    test('the wallet transaction decides the displayed status', () {
      final transaction = Transaction(
        payjoin: senderSession(PayjoinStatus.requested, txId: 'pj'),
        walletTransaction: walletTx('pj'),
      );
      final animation = transactionPaymentAnimation(
        state(transaction),
        labels,
      )!;
      expect(animation.progress.completed, 2);
    });
  });

  group('exchange order swap', () {
    test('a payout to an app wallet waits for its confirmation', () {
      final transaction = Transaction(
        orderSwap: orderSwap(
          destinationWalletId: 'destination',
          payoutTxId: 'payout',
        ),
      );
      final waiting = transactionPaymentAnimation(state(transaction), labels)!;
      expect(waiting.network, BullPaymentNetwork.exchange);
      expect(waiting.progress.steps, [
        'Sending payin',
        'Payin broadcast',
        'Payout in progress',
        'Payout broadcast',
        'Confirmed',
      ]);
      expect(waiting.progress.completed, 3);
      expect(waiting.phase, BullPaymentPhase.sending);
      // The exchange's completion plus the confirmed payout end the payment;
      // a confirmation alone does not.
      final confirmedPayout = walletTx(
        'payout',
        confirmed: true,
        walletId: 'destination',
      );
      final early = transactionPaymentAnimation(
        state(transaction),
        labels,
        settlement: confirmedPayout,
      )!;
      expect(early.phase, BullPaymentPhase.sending);
      expect(early.progress.isComplete, isFalse);
      final completed = Transaction(
        orderSwap: orderSwap(
          status: OrderSwapLocalStatus.completed,
          destinationWalletId: 'destination',
          payoutTxId: 'payout',
        ),
      );
      final done = transactionPaymentAnimation(
        state(completed),
        labels,
        settlement: confirmedPayout,
      )!;
      expect(done.phase, BullPaymentPhase.success);
      expect(done.progress.isComplete, isTrue);
    });

    test('an external destination ends on the exchange completion', () {
      final record = orderSwap(status: OrderSwapLocalStatus.completed);
      expect(settlementTargetOf(Transaction(orderSwap: record)), isNull);
      final animation = transactionPaymentAnimation(
        state(Transaction(orderSwap: record)),
        labels,
      )!;
      expect(animation.progress.steps.last, 'Completed');
      expect(animation.phase, BullPaymentPhase.success);
      expect(animation.amountSat, 1000);
    });

    test('a swap paid from outside the app has no animation', () {
      final record = orderSwap(
        sourceWalletId: null,
        destinationWalletId: 'destination',
      );
      expect(
        transactionPaymentAnimation(
          state(Transaction(orderSwap: record)),
          labels,
        ),
        isNull,
      );
    });

    test('an order swap beats the wallet transaction it holds', () {
      final animation = transactionPaymentAnimation(
        state(
          Transaction(
            orderSwap: orderSwap(destinationWalletId: 'destination'),
            walletTransaction: walletTx('payin'),
          ),
        ),
        labels,
      )!;
      expect(animation.progress.steps.first, 'Sending payin');
      expect(animation.amountSat, 990);
      expect(animation.direction, BullPaymentDirection.outgoing);
    });
  });

  group('Buy order', () {
    test('a Bitcoin payout is shown from the order snapshot', () {
      final animation = transactionPaymentAnimation(
        state(Transaction(order: buyOrder())),
        labels,
      )!;
      expect(animation.network, BullPaymentNetwork.exchange);
      expect(
        animation.title,
        const TransactionPaymentText.word(TransactionPaymentWord.titleBuy),
      );
      expect(animation.progress.exchange?.wallet, BullExchangeWallet.bitcoin);
      expect(animation.direction, BullPaymentDirection.incoming);
      expect(animation.progress.sentStep, isNull);
      expect(animation.amountSat, 100000);
      expect(animation.progress.steps, [
        'Order placed',
        'Payout in progress',
        'Payout broadcast',
        'Payout sent',
      ]);
      expect(animation.progress.completed, 1);
      expect(animation.phase, BullPaymentPhase.sending);
      expect(animation.amountIsFunded, isTrue);
    });

    test('a Lightning payout has three statuses and completes', () {
      final animation = transactionPaymentAnimation(
        state(
          Transaction(
            order: buyOrder(
              payout: OrderPayoutStatus.completed,
              method: OrderPaymentMethod.lnInvoice,
            ),
          ),
        ),
        labels,
      )!;
      expect(animation.network, BullPaymentNetwork.exchange);
      expect(animation.progress.exchange?.wallet, BullExchangeWallet.lightning);
      expect(animation.progress.steps.length, 3);
      expect(animation.phase, BullPaymentPhase.success);
    });

    test('an expired unfunded buy shows its fiat quote, not a credit', () {
      final animation = transactionPaymentAnimation(
        state(
          Transaction(
            order: buyOrder().copyWith(
              orderStatus: OrderStatus.expired,
              payinStatus: OrderPayinStatus.awaitingPayment,
              payoutStatus: OrderPayoutStatus.notStarted,
            ),
          ),
        ),
        labels,
      );
      expect(animation?.amountSat, isNull);
      expect(animation?.fiatAmount, (value: 100, currency: 'CAD'));
      expect(animation?.amountIsFunded, isFalse);
    });
  });

  group('Sell order', () {
    test('a Bitcoin payin is followed to its payout', () {
      final animation = transactionPaymentAnimation(
        state(Transaction(order: sellOrder(payin: OrderPayinStatus.completed))),
        labels,
      )!;
      expect(animation.network, BullPaymentNetwork.exchange);
      expect(
        animation.title,
        const TransactionPaymentText.word(TransactionPaymentWord.titleSell),
      );
      expect(animation.progress.exchange?.wallet, BullExchangeWallet.bitcoin);
      expect(animation.direction, BullPaymentDirection.outgoing);
      expect(animation.progress.steps, [
        'Signing',
        'Payin broadcast',
        'Payin confirmed',
        'Fiat credited',
      ]);
      expect(animation.progress.completed, 2);
      expect(animation.phase, BullPaymentPhase.sending);
      expect(
        animation.status,
        const TransactionPaymentText.text('Payin confirmed'),
      );
    });

    test('a completed payout succeeds', () {
      final animation = transactionPaymentAnimation(
        state(
          Transaction(
            order: sellOrder(
              payin: OrderPayinStatus.completed,
              payout: OrderPayoutStatus.completed,
            ),
          ),
        ),
        labels,
      )!;
      expect(animation.phase, BullPaymentPhase.success);
      expect(animation.progress.completed, 4);
      expect(
        animation.status,
        const TransactionPaymentText.text('Fiat credited'),
      );
    });

    test('a bank payout ends on Paid, not on a credited balance', () {
      final animation = transactionPaymentAnimation(
        state(
          Transaction(
            order: sellOrder(
              payin: OrderPayinStatus.completed,
              payout: OrderPayoutStatus.completed,
              payoutMethod: OrderPaymentMethod.sepa,
            ),
          ),
        ),
        labels,
      )!;
      expect(animation.progress.exchange?.fiatBalance, isFalse);
      expect(animation.progress.steps.last, 'Paid');
      expect(animation.status, const TransactionPaymentText.text('Paid'));
    });

    test('a Lightning payin is paid, received, then credited', () {
      final animation = transactionPaymentAnimation(
        state(
          Transaction(
            order: sellOrder(
              payin: OrderPayinStatus.completed,
              payout: OrderPayoutStatus.completed,
              method: OrderPaymentMethod.lnInvoice,
            ),
          ),
        ),
        labels,
      )!;
      expect(animation.network, BullPaymentNetwork.exchange);
      expect(animation.progress.steps, [
        'Paying invoice',
        'Payin received',
        'Fiat credited',
      ]);
    });

    test('a rejected payin fails on its own status', () {
      final animation = transactionPaymentAnimation(
        state(Transaction(order: sellOrder(payin: OrderPayinStatus.rejected))),
        labels,
      )!;
      expect(animation.phase, BullPaymentPhase.failed);
      expect(animation.progress.failedAt, 2);
      expect(
        animation.status,
        const TransactionPaymentText.word(TransactionPaymentWord.failed),
      );
    });
  });

  group('Pay order', () {
    test('a fiat-only pay is drawn from the bank to the recipient', () {
      final animation = transactionPaymentAnimation(
        state(Transaction(order: fiatOnlyPayOrder())),
        labels,
      )!;
      expect(animation.network, BullPaymentNetwork.exchange);
      expect(
        animation.title,
        const TransactionPaymentText.word(TransactionPaymentWord.titlePay),
      );
      expect(animation.progress.exchange?.wallet, isNull);
      expect(animation.progress.steps, [
        'Order placed',
        'Payin received',
        'Recipient paid',
      ]);
      expect(animation.progress.completed, 1);
      expect(animation.fiatAmount, (value: 100, currency: 'CRC'));
      expect(animation.amountIsFunded, isTrue);
    });

    test('an expired unfunded fiat quote has no debit sign', () {
      final animation = transactionPaymentAnimation(
        state(
          Transaction(
            order: fiatOnlyPayOrder().copyWith(
              orderStatus: OrderStatus.expired,
              payinStatus: OrderPayinStatus.awaitingPayment,
              payoutStatus: OrderPayoutStatus.notStarted,
            ),
          ),
        ),
        labels,
      );
      expect(animation?.fiatAmount, (value: 100, currency: 'CRC'));
      expect(animation?.amountIsFunded, isFalse);
    });
  });

  group('no animation', () {
    test('while loading', () {
      expect(transactionPaymentAnimation(state(null), labels), isNull);
    });

    test('for an empty transaction', () {
      expect(
        transactionPaymentAnimation(state(const Transaction()), labels),
        isNull,
      );
    });
  });

  group('settlement target', () {
    test('is the transaction itself for a direct wallet transaction', () {
      expect(
        settlementTargetOf(Transaction(walletTransaction: walletTx('tx'))),
        const TransactionSettlementTarget(walletId: 'wallet', txId: 'tx'),
      );
    });

    test('is null for a swap that pays nobody of this app', () {
      expect(settlementTargetOf(Transaction(swap: lnSend())), isNull);
      expect(settlementTargetOf(null), isNull);
    });

    test('is the payout only when the destination is an app wallet', () {
      expect(
        settlementTargetOf(
          Transaction(
            orderSwap: orderSwap(
              destinationWalletId: 'destination',
              payoutTxId: 'payout',
            ),
          ),
        ),
        const TransactionSettlementTarget(
          walletId: 'destination',
          txId: 'payout',
          isLiquid: true,
        ),
      );
      expect(
        settlementTargetOf(
          Transaction(orderSwap: orderSwap(payoutTxId: 'payout')),
        ),
        isNull,
      );
    });
  });
}
