import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<BuildContext> _context(WidgetTester tester, Locale locale) async {
  late BuildContext context;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeData(AppThemeType.light),
      locale: locale,
      supportedLocales: BullUiLocalizations.supportedLocales,
      localizationsDelegates: bullUiLocalizationsDelegates,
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
    for (final locale in BullUiLocalizations.supportedLocales) {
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
        TransactionPaymentWord.broadcastWaiting: BullUiLocalizations.of(context)
            .transactionBroadcastWaiting,
        TransactionPaymentWord.broadcastWaitExpired: BullUiLocalizations.of(
          context,
        ).transactionBroadcastWaitExpired,
        TransactionPaymentWord.expired: 'Expired',
        TransactionPaymentWord.swapExpired: 'Expired',
        TransactionPaymentWord.payjoinWithoutChip: 'Without Payjoin',
        TransactionPaymentWord.payjoinFallbackBroadcast: 'The Payjoin did not complete: a standard Bitcoin transaction was broadcast instead.',
        TransactionPaymentWord.payjoinReceiveFallbackStandard: 'The Payjoin did not complete: the payment arrived as a standard Bitcoin transaction.',
        TransactionPaymentWord.titleBuy: 'Buy',
        TransactionPaymentWord.titleSell: 'Sell',
        TransactionPaymentWord.titlePay: 'Pay',
        TransactionPaymentWord.amountExpectedCredit:
            'Expected destination credit',
        TransactionPaymentWord.destinationQuoteRefundPending:
            'Original destination quote · Refund pending',
        TransactionPaymentWord.amountRequestedNotReceived:
            BullUiLocalizations.of(context).paymentAmountRequestedNotReceived,
        TransactionPaymentWord.amountRequested: 'Requested amount',
        TransactionPaymentWord.notFundedExpired: BullUiLocalizations.of(context)
            .txDetailsNotFundedExpired,
        TransactionPaymentWord.amountUnfunded: BullUiLocalizations.of(context)
            .paymentAmountUnfunded,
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
      BullUiLocalizations.of(context).paymentStatusFailed,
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
