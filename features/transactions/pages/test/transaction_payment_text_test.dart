import 'package:bull_ui/testing.dart' show testBullThemeData;
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<BuildContext> _context(WidgetTester tester, Locale locale) async {
  late BuildContext context;
  await tester.pumpWidget(
    MaterialApp(
      theme: testBullThemeData(Brightness.light),
      locale: locale,
      supportedLocales: TransactionsLocalizations.supportedLocales,
      localizationsDelegates: const [
        TransactionsLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      home: Builder(
        builder: (c) {
          context = c;
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return context;
}

void main() {
  testWidgets('every payment word is worded in every locale', (tester) async {
    for (final locale in TransactionsLocalizations.supportedLocales) {
      final context = await _context(tester, locale);
      for (final word in TransactionPaymentWord.values) {
        expect(
          word.resolve(context).trim(),
          isNotEmpty,
          reason: '${word.name} in $locale',
        );
      }
    }
  });

  testWidgets('the words read as the status scene read before', (tester) async {
    final context = await _context(tester, const Locale('en'));
    expect(
      {
        for (final word in TransactionPaymentWord.values)
          word: word.resolve(context),
      },
      {
        TransactionPaymentWord.refunded: 'Refunded',
        TransactionPaymentWord.refundInProgress: 'Refund in progress',
        TransactionPaymentWord.failed: 'Failed',
        TransactionPaymentWord.pendingMempool: 'Pending in the mempool',
        TransactionPaymentWord.broadcastWaiting: TransactionsLocalizations.of(
          context,
        ).transactionBroadcastWaiting,
        TransactionPaymentWord.broadcastWaitExpired:
            TransactionsLocalizations.of(context)
                .transactionBroadcastWaitExpired,
        TransactionPaymentWord.swapExpired: 'Expired',
        TransactionPaymentWord.sendingPayment: 'Sending payment…',
        TransactionPaymentWord.sendingPaymentDetails:
            'Signing and broadcasting your transaction.',
        TransactionPaymentWord.paymentSent: 'Payment sent',
        TransactionPaymentWord.paymentSentDetails: 'Waiting for the Bitcoin network to confirm it. You can close this screen.',
        TransactionPaymentWord.paymentSentLate: 'It’s taking longer than usual to appear in your wallet. Don’t send it again.',
        TransactionPaymentWord.paymentConfirmed: 'Payment confirmed',
        TransactionPaymentWord.paymentConfirmedDetails:
            'The Bitcoin network has confirmed your payment.',
        TransactionPaymentWord.receivingPayment: 'Receiving payment…',
        TransactionPaymentWord.paymentIncoming: 'Payment incoming',
        TransactionPaymentWord.paymentIncomingDetails: 'Waiting for the Bitcoin network to confirm it. It can still be reversed.',
        TransactionPaymentWord.paymentReceived: 'Payment received',
        TransactionPaymentWord.paymentReceivedDetails:
            'The Bitcoin network has confirmed this payment.',
        TransactionPaymentWord.payjoinSendSetup:
            'Arranging Payjoin with the recipient…',
        TransactionPaymentWord.payjoinSendReady:
            'Payjoin is ready. Sending your payment.',
        TransactionPaymentWord.payjoinSendFailed: 'Payjoin failed, so this is a regular payment. Waiting for the Bitcoin network to confirm it.',
        TransactionPaymentWord.payjoinSendExpired: 'This payment may still go through. Check Transactions before paying again.',
        TransactionPaymentWord.payjoinReceiveSetup:
            'Arranging Payjoin with the sender…',
        TransactionPaymentWord.payjoinReceiveReady:
            'Payjoin is ready. Waiting for the sender to send the payment.',
        TransactionPaymentWord.payjoinReceiveFailed: 'Payjoin failed, so this is a regular payment. Waiting for the Bitcoin network to confirm it. It can still be reversed.',
        TransactionPaymentWord.payjoinReceiveExpired:
            'You can still receive this as a regular payment.',
        TransactionPaymentWord.payjoinReceiveNoPayment:
            'The payjoin window closed and no payment arrived.',
        TransactionPaymentWord.payjoinExpired: 'Payjoin expired',
        TransactionPaymentWord.paymentPaused: 'Payment paused',
        TransactionPaymentWord.paymentPausedDetails:
            'Your wallet can’t finish this yet. Don’t start a new payment.',
        TransactionPaymentWord.titleSwap: 'Swap',
        TransactionPaymentWord.swapSending:
            'Sending your funds to the Boltz swap provider.',
        TransactionPaymentWord.lightningWaitingPaid: 'Your funds have been sent. Waiting for the Boltz swap provider to pay the recipient.',
        TransactionPaymentWord.lightningPaid:
            'The recipient has been paid. Finishing up.',
        TransactionPaymentWord.paymentCompleted: 'Payment completed',
        TransactionPaymentWord.paymentCompletedDetails:
            'Your recipient has received the funds over the Lightning Network.',
        TransactionPaymentWord.waitingForPayment: 'Waiting for payment…',
        TransactionPaymentWord.waitingForPaymentDetails:
            'This updates when the Lightning payment arrives.',
        TransactionPaymentWord.fundsReceived: 'The funds have been sent to your wallet. You can close this screen.',
        TransactionPaymentWord.paymentNotReceived: 'Payment not received',
        TransactionPaymentWord.paymentNotReceivedDetails: 'The Lightning payment didn’t complete. Anything sent goes back to the sender automatically. To get paid, create a new invoice.',
        TransactionPaymentWord.swapInProgress: 'Swap in progress',
        TransactionPaymentWord.swapWaiting: 'Your funds have been sent. Waiting for the Boltz swap provider to do its part.',
        TransactionPaymentWord.swapCompleted: 'Swap completed',
        TransactionPaymentWord.swapConfirmed: 'Swap confirmed',
        TransactionPaymentWord.chainSwapping: 'Your funds are with the Boltz swap provider. Waiting for it to do its part.',
        TransactionPaymentWord.chainPaid: 'The payment has been sent to the recipient. You can close this screen.',
        TransactionPaymentWord.paymentFailed: 'Payment failed',
        TransactionPaymentWord.swapFailed: 'Swap failed',
        TransactionPaymentWord.fundsNeverLeft:
            'Your funds never left your wallet. You can try again.',
        TransactionPaymentWord.refundPending:
            'Your funds will come back to your wallet.',
        TransactionPaymentWord.refundDone:
            'Your funds have been sent back to your wallet.',
        TransactionPaymentWord.checkingPayment: 'Checking your payment',
        TransactionPaymentWord.checkingPaymentDetails: 'The payment didn’t go through. If your funds left your wallet, they will come back.',
        TransactionPaymentWord.checkingSwap: 'Checking your swap',
        TransactionPaymentWord.checkingSwapDetails: 'The swap didn’t go through. If your funds left your wallet, they will come back.',
        TransactionPaymentWord.titleBuy: 'Buy',
        TransactionPaymentWord.titleSell: 'Sell',
        TransactionPaymentWord.titlePay: 'Pay',
        TransactionPaymentWord.amountExpectedCredit:
            'Expected destination credit',
        TransactionPaymentWord.amountRequestedNotReceived:
            TransactionsLocalizations.of(context)
                .paymentAmountRequestedNotReceived,
        TransactionPaymentWord.amountRequested: 'Requested amount',
        TransactionPaymentWord.notFundedExpired: TransactionsLocalizations.of(
          context,
        ).txDetailsNotFundedExpired,
        TransactionPaymentWord.amountUnfunded: TransactionsLocalizations.of(
          context,
        ).paymentAmountUnfunded,
      },
    );
  });

  testWidgets('a status resolves as a word or as the label it carries', (
    tester,
  ) async {
    final context = await _context(tester, const Locale('it'));
    const word = TransactionPaymentText.word(TransactionPaymentWord.failed);
    expect(
      word.resolve(context),
      TransactionsLocalizations.of(context).paymentStatusFailed,
    );
    expect(
      const TransactionPaymentText.text('Signing').resolve(context),
      'Signing',
    );
    expect(
      word,
      const TransactionPaymentText.word(TransactionPaymentWord.failed),
    );
    expect(word, isNot(const TransactionPaymentText.text('Failed')));
  });
}
