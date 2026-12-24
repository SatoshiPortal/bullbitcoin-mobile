import 'package:bull_ui/testing.dart' show testBullThemeData;
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionPaymentStatus,
        TransactionPaymentStatusData,
        TransactionPaymentText,
        TransactionsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

void main() {
  Future<void> pumpStatus(
    WidgetTester tester, {
    required Brightness theme,
    required bool hideAmounts,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: testBullThemeData(theme),
      localizationsDelegates: const [
        TransactionsLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(402, 874),
          disableAnimations: true,
        ),
        child: BullAmountScope(
          snapshot: BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: hideAmounts,
            isReady: true,
          ),
          writeUnit: (_) async => false,
          child: TransactionPaymentStatus(
            data: TransactionPaymentStatusData(
              network: .bitcoin,
              direction: .outgoing,
              phase: .success,
              progress: BullPaymentProgress(
                steps: ['Broadcasted', 'Confirmed'],
                completed: 2,
              ),
              status: const TransactionPaymentText.text('Confirmed'),
              amountSat: 100016,
              amountSign: BullAmountSign.debit,
              fiatEquivalent: '60.41 USD',
            ),
            onClose: () {},
            bottom: BullButton.secondary(label: 'Retry', onPressed: () {}),
          ),
        ),
      ),
    ),
  );

  for (final theme in Brightness.values) {
    testWidgets('status amount and outline use OLED ink in $theme', (
      tester,
    ) async {
      await pumpStatus(tester, theme: theme, hideAmounts: false);

      final headline = find.text('CONFIRMED');
      final amountText = find.text('−100,016');
      expect(amountText, findsOneWidget);
      expect(
        tester.widget<BullAmountHero>(find.byType(BullAmountHero)).compact,
        isTrue,
      );
      expect(tester.getTopLeft(amountText).dx, tester.getTopLeft(headline).dx);
      expect(
        find.textContaining('60.41 USD', findRichText: true),
        findsOneWidget,
      );
      final amount = tester.element(amountText);
      final retry = tester.element(find.text('Retry'));
      expect(
        amount.bull.text,
        testBullThemeData(Brightness.dark).extension<BullTheme>()?.text,
      );
      expect(retry.bull.text, amount.bull.text);
      final changeUnit = find.byTooltip('Show this amount in BTC');
      expect(changeUnit, findsOneWidget);
      await tester.tap(changeUnit);
      await tester.pump();
      expect(find.text('−0.00100016'), findsOneWidget);
    });
  }

  testWidgets('privacy settings mask the signed value and its quote', (
    tester,
  ) async {
    await pumpStatus(tester, theme: Brightness.light, hideAmounts: true);

    expect(find.textContaining('100,016'), findsNothing);
    expect(find.textContaining('60.41 USD', findRichText: true), findsNothing);
  });
}
