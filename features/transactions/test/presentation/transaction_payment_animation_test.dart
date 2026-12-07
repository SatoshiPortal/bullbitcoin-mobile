import 'package:clock/clock.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/generated/l10n/transactions_localizations_en.dart';
import 'package:transactions/generated/l10n/transactions_localizations_fr.dart';
import 'package:transactions/testing.dart';

import 'animation_fixtures.dart';

TransactionDetailsState state(Transaction? transaction) =>
    TransactionDetailsState(transaction: transaction);

LnSendSwap lnSend() => Swap.lnSend(
  id: 'send',
  keyIndex: 0,
  type: SwapType.bitcoinToLightning,
  status: SwapStatus.paid,
  network: BitcoinNetwork.testnet,
  creationTime: DateTime.utc(2026),
  sendWalletId: 'wallet',
  invoice: 'lnbc',
  paymentAddress: 'address',
  paymentAmount: 1000,
  sendTxid: 'lockup',
) as LnSendSwap;

ChainSwap chain({
  SwapStatus status = SwapStatus.completed,
  String? receiveWalletId,
  String? receiveTxid,
  String? sendTxid = 'lockup',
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
) as ChainSwap;

void main() {
  final labels = TransactionsLocalizationsEn();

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
      expect(pending.progress.steps, ['Signing', 'Broadcasted', 'Confirmed']);
      expect(pending.progress.completed, 1);
      expect(pending.progress.currentState, BullPaymentStepState.broadcast);
      expect(pending.progress.sentStep, 1);
      expect(pending.progress.hasReachedSent, isTrue);
      expect(pending.amountSat, 1000);
      expect(pending.status, 'Pending in the mempool');

      final confirmed = transactionPaymentAnimation(
        state(Transaction(walletTransaction: walletTx('tx', confirmed: true))),
        labels,
      )!;
      expect(confirmed.phase, BullPaymentPhase.success);
      expect(confirmed.status, 'Confirmed');
    });

    test('receive is detected, then confirmed', () {
      final pending = transactionPaymentAnimation(
        state(Transaction(walletTransaction: walletTx('tx', incoming: true))),
        labels,
      )!;
      expect(pending.direction, BullPaymentDirection.incoming);
      // The receive flow's own wording, so a status reads the same everywhere.
      expect(pending.progress.steps, ['Payment detected', 'Confirmed']);
      final fr = transactionPaymentAnimation(
        state(Transaction(walletTransaction: walletTx('tx', incoming: true))),
        TransactionsLocalizationsFr(),
      )!;
      expect(fr.progress.steps, ['Paiement détecté', 'Confirmé']);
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
      expect(unconfirmed.progress.steps, [
        'Boltz lockup',
        'Claim broadcast',
        'Completed',
      ]);
      expect(unconfirmed.progress.completed, 2);
      expect(unconfirmed.phase, BullPaymentPhase.success);

      final unobserved = transactionPaymentAnimation(
        state(transaction),
        labels,
      )!;
      expect(unobserved.progress.completed, 2);
      expect(unobserved.phase, BullPaymentPhase.success);
    });

    test('Lightning send is a four status Boltz payment', () {
      final animation = transactionPaymentAnimation(
        state(Transaction(swap: lnSend())),
        labels,
      )!;
      expect(animation.network, BullPaymentNetwork.boltz);
      expect(animation.progress.sentStep, isNull);
      expect(animation.amountSat, isNull); // No amount in the invoice fixture.
      expect(animation.direction, BullPaymentDirection.outgoing);
      expect(animation.progress.steps, [
        'Sending lockup',
        'Lockup sent',
        'Invoice paid',
        'Completed',
      ]);
    });

    test('a chain swap to an app wallet ends on the observed claim', () {
      final transaction = Transaction(
        swap: chain(receiveWalletId: 'receiver', receiveTxid: 'claim'),
      );
      final waiting = transactionPaymentAnimation(state(transaction), labels)!;
      expect(waiting.progress.steps.last, 'Confirmed');
      expect(waiting.phase, BullPaymentPhase.sending);
      expect(waiting.amountSat, 1000);
      final done = transactionPaymentAnimation(
        state(transaction),
        labels,
        settlement: walletTx('claim', confirmed: true, walletId: 'receiver'),
      )!;
      expect(done.phase, BullPaymentPhase.success);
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
      expect(animation.status, 'Sending lockup');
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
      expect(animation.status, 'Refund in progress');
      expect(transactionHasPendingRecovery(transaction), isTrue);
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

    test('a completed send is confirmed by its observed transaction', () {
      final transaction = Transaction(
        payjoin: senderSession(PayjoinStatus.completed, txId: 'pj'),
      );
      final broadcast = transactionPaymentAnimation(
        state(transaction),
        labels,
      )!;
      expect(broadcast.network, BullPaymentNetwork.payjoin);
      expect(broadcast.amountSat, 50000);
      expect(broadcast.direction, BullPaymentDirection.outgoing);
      expect(broadcast.progress.completed, 2);
      expect(broadcast.phase, BullPaymentPhase.sending);
      expect(
        (broadcast.fallbackChipLabel, broadcast.explanation),
        (null, null),
      );
      final confirmed = transactionPaymentAnimation(
        state(transaction),
        labels,
        settlement: walletTx('pj', confirmed: true),
      )!;
      expect(confirmed.phase, BullPaymentPhase.success);
      expect(
        (confirmed.fallbackChipLabel, confirmed.explanation),
        (null, null),
      );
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

    for (final (source, transaction) in [
      ('session', Transaction(payjoin: senderSession(PayjoinStatus.aborted))),
      (
        'original txid',
        Transaction(
          payjoin: senderSession(PayjoinStatus.requested, txId: 'proposal'),
          walletTransaction: walletTx('original'),
        ),
      ),
    ]) {
      test(
        'an aborted send from $source projects the fallback chip and explanation',
        () {
          expect(transaction.displayPayjoinStatus, PayjoinStatus.aborted);
          for (final (settlement, phase, headline) in [
            (null, BullPaymentPhase.sending, 'Pending in the mempool'),
            (
              walletTx('original', confirmed: true),
              BullPaymentPhase.success,
              'Confirmed',
            ),
          ]) {
            final animation = transactionPaymentAnimation(
              state(transaction),
              labels,
              settlement: settlement,
            );
            expect(animation?.direction, BullPaymentDirection.outgoing);
            expect(animation?.phase, phase);
            expect(animation?.status, headline);
            expect(animation?.progress.skippedAt, 1);
            expect(animation?.progress.steps[1], 'Proposed');
            expect(
              (animation?.fallbackChipLabel, animation?.explanation),
              (
                'Without Payjoin',
                'The Payjoin did not complete: a standard Bitcoin transaction was broadcast instead.',
              ),
            );
          }
        },
      );
    }

    test('an expired send without broadcast does not show a fallback', () {
      final animation = transactionPaymentAnimation(
        state(Transaction(payjoin: senderSession(PayjoinStatus.expired))),
        labels,
      );
      expect(animation?.status, labels.paymentStatusExpired);
      expect(animation?.progress.currentState, BullPaymentStepState.held);
      expect(animation?.progress.skippedAt, isNull);
      expect(
        (animation?.fallbackChipLabel, animation?.explanation),
        (null, null),
      );
    });

    test('an aborted receive carries the fallback chip with receiver copy', () {
      final transaction = Transaction(
        payjoin: receiverSession(PayjoinStatus.aborted),
      );
      for (final (settlement, phase, headline) in [
        (null, BullPaymentPhase.sending, 'Pending in the mempool'),
        (
          walletTx('original', incoming: true, confirmed: true),
          BullPaymentPhase.success,
          'Confirmed',
        ),
      ]) {
        final animation = transactionPaymentAnimation(
          state(transaction),
          labels,
          settlement: settlement,
        );
        expect(animation?.direction, BullPaymentDirection.incoming);
        expect(animation?.phase, phase);
        expect(animation?.status, headline);
        expect(animation?.progress.skippedAt, 1);
        expect(animation?.progress.steps[1], 'Proposal sent');
        expect(
          (animation?.fallbackChipLabel, animation?.explanation),
          (
            'Without Payjoin',
            'The Payjoin did not complete: the sender broadcast a standard '
                'Bitcoin transaction instead.',
          ),
        );
      }
    });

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

    test('a completed receive is incoming', () {
      final transaction = Transaction(
        payjoin: receiverSession(PayjoinStatus.completed, txId: 'pj'),
      );
      final animation = transactionPaymentAnimation(
        state(transaction),
        labels,
        settlement: walletTx('pj', incoming: true, confirmed: true),
      )!;
      expect(animation.direction, BullPaymentDirection.incoming);
      expect(animation.progress.steps, [
        'Original received',
        'Proposal sent',
        'Payment detected',
        'Confirmed',
      ]);
      expect(animation.phase, BullPaymentPhase.success);
    });

    test('a manual original broadcast is a pending recovery', () {
      expect(
        transactionHasPendingRecovery(
          Transaction(payjoin: senderSession(PayjoinStatus.requested)),
        ),
        isTrue,
      );
      expect(
        transactionHasPendingRecovery(
          Transaction(payjoin: senderSession(PayjoinStatus.completed)),
        ),
        isFalse,
      );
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
            orderSwap: orderSwap(),
            walletTransaction: walletTx('payin'),
          ),
        ),
        labels,
      )!;
      expect(animation.progress.steps.first, 'Sending payin');
      expect(animation.amountSat, 990);
    });
  });

  group('Buy order', () {
    test('a Bitcoin payout is shown from the order snapshot', () {
      final animation = transactionPaymentAnimation(
        state(Transaction(order: buyOrder())),
        labels,
      )!;
      expect(animation.network, BullPaymentNetwork.exchange);
      expect(animation.title, 'Buy');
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
    });

    group('explanation', () {
      TransactionPaymentAnimation explain(BuyOrder order, {DateTime? now}) =>
          withClock(
            Clock.fixed(now ?? DateTime.utc(2026, 1, 1, 0, 1)),
            () => transactionPaymentAnimation(
              state(Transaction(order: order)),
              labels,
              dateLocale: 'en',
            )!,
          );

      test('an ordinary buy has none', () {
        expect(explain(buyOrder()).explanation, isNull);
      });

      setUpAll(() => initializeDateFormatting('en'));

      group('a scheduled payout', () {
        final now = DateTime.utc(2026, 1, 1, 0, 1);

        test('names its time when it is today', () {
          final at = DateTime.utc(2026, 1, 1, 0, 30);
          final animation = explain(buyOrder(scheduledPayout: at), now: now);
          expect(
            animation.explanation,
            'Your payout will be sent at ${DateFormat.jm('en').format(at.toLocal())}',
          );
        });

        test('adds the date when it is another day', () {
          final at = DateTime.utc(2026, 1, 3, 12);
          final animation = explain(buyOrder(scheduledPayout: at), now: now);
          expect(
            animation.explanation,
            'Your payout will be sent on '
            '${DateFormat.yMMMd('en').add_jm().format(at.toLocal())}',
          );
        });

        test('shares the line with the Payjoin note', () {
          final at = DateTime.utc(2026, 1, 1, 0, 30);
          final order = buyOrder(
            scheduledPayout: at,
            payjoinEndpoint: 'bitcoin:bc1q?pj=https://pj',
          );
          expect(
            explain(order, now: now).explanation,
            'Your payout will be sent at ${DateFormat.jm('en').format(at.toLocal())}\n'
            'Payjoin in progress',
          );
        });

        test('says nothing of a time already past', () {
          final past = DateTime.utc(2026, 1, 1, 0, 0, 30);
          expect(
            explain(buyOrder(scheduledPayout: past), now: now).explanation,
            isNull,
          );
          // The Payjoin note still stands alone.
          expect(
            explain(
              buyOrder(
                scheduledPayout: past,
                payjoinEndpoint: 'bitcoin:bc1q?pj=https://pj',
              ),
              now: now,
            ).explanation,
            'Payjoin in progress',
          );
        });

        test('is silent once the payout completed or went out', () {
          final at = DateTime.utc(2026, 1, 1, 0, 30);
          expect(
            explain(
              buyOrder(
                scheduledPayout: at,
                payout: OrderPayoutStatus.completed,
              ),
              now: now,
            ).explanation,
            isNull,
          );
          expect(
            explain(
              buyOrder(scheduledPayout: at, payoutTransactionId: 'sent-tx'),
              now: now,
            ).explanation,
            isNull,
          );
        });

        test('yields to a failed payout', () {
          final order = buyOrder(
            scheduledPayout: DateTime.utc(2026, 1, 1, 0, 30),
            payout: OrderPayoutStatus.failed,
          );
          expect(
            explain(order, now: now).explanation,
            startsWith('The exchange could not'),
          );
        });
      });

      test('a Payjoin still negotiating says so inside its window', () {
        final order = buyOrder(payjoinEndpoint: 'bitcoin:bc1q?pj=https://pj');
        expect(explain(order).explanation, 'Payjoin in progress');
        // Past the window the payout goes out as an ordinary transaction.
        expect(
          explain(order, now: DateTime.utc(2026, 1, 1, 0, 10)).explanation,
          isNull,
        );
      });

      test('a Payjoin the exchange settled through is named', () {
        final order = buyOrder(
          payjoinEndpoint: 'bitcoin:bc1q?pj=https://pj',
          payjoinTxid: 'pj-tx',
          payoutTransactionId: 'pj-tx',
        );
        expect(explain(order).explanation, 'Payjoin succeeded');
      });

      test('a payout that fell back is never presented as a Payjoin', () {
        final order = buyOrder(
          payjoinEndpoint: 'bitcoin:bc1q?pj=https://pj',
          payoutTransactionId: 'plain-tx',
        );
        expect(
          explain(order).explanation,
          'Bitcoin sent to your wallet via regular send',
        );
      });

      test('a failed payout points to support, ahead of any Payjoin note', () {
        final order = buyOrder(
          payout: OrderPayoutStatus.failed,
          payjoinEndpoint: 'bitcoin:bc1q?pj=https://pj',
        );
        final animation = explain(order);
        expect(animation.phase, BullPaymentPhase.failed);
        expect(
          animation.explanation,
          'The exchange could not complete this payout. Contact support.',
        );
      });

      test('a cancelled order is not sent to support', () {
        final order = buyOrder(scheduledPayout: DateTime.utc(2026, 1, 1, 0, 30))
            .copyWith(orderStatus: OrderStatus.canceled);
        final animation = explain(order);
        expect(animation.phase, BullPaymentPhase.failed);
        expect(animation.explanation, isNull);
      });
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
  });

  group('Sell order', () {
    test('a Bitcoin payin is followed to its payout', () {
      final animation = transactionPaymentAnimation(
        state(Transaction(order: sellOrder(payin: OrderPayinStatus.completed))),
        labels,
      )!;
      expect(animation.network, BullPaymentNetwork.exchange);
      expect(animation.title, 'Sell');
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
      expect(animation.status, 'Payin confirmed');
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
      expect(animation.status, 'Fiat credited');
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
      expect(animation.status, 'Paid');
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
      expect(animation.status, 'Failed');
    });
  });

  group('Pay order', () {
    test('a fiat-only pay is drawn from the bank to the recipient', () {
      final animation = transactionPaymentAnimation(
        state(Transaction(order: fiatOnlyPayOrder())),
        labels,
      )!;
      expect(animation.network, BullPaymentNetwork.exchange);
      expect(animation.title, 'Pay');
      expect(animation.progress.exchange?.wallet, isNull);
      expect(animation.progress.steps, [
        'Order placed',
        'Payin received',
        'Recipient paid',
      ]);
      expect(animation.progress.completed, 1);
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
