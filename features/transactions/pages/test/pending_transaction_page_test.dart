import 'package:bull_ui/testing.dart' show testBullThemeData;
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountHero,
        BullAmountScope,
        BullAmountSnapshot,
        BullPaymentProgress,
        bullUiLocalizationsDelegates;
import 'package:transactions_pages/transactions_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  testWidgets('pending status displays the supplied progress and closes', (
    tester,
  ) async {
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.light),
        localizationsDelegates: const [
          TransactionsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            disableAnimations: true,
          ),
          child: TransactionPaymentStatus(
            data: TransactionPaymentStatusData(
              network: .bitcoin,
              direction: .outgoing,
              phase: .sending,
              progress: BullPaymentProgress(
                steps: ['Signing', 'Broadcasted', 'Confirmed'],
                completed: 1,
                sentStep: 1,
                currentState: .broadcast,
              ),
              status: const TransactionPaymentText.word(
                TransactionPaymentWord.pendingMempool,
              ),
            ),
            onClose: () => closed = true,
          ),
        ),
      ),
    );
    expect(find.text('PENDING IN THE MEMPOOL'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    expect(closed, isTrue);
  });

  for (final hidden in [false, true]) {
    testWidgets('an order shows its fiat over its bitcoin, hidden: $hidden', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(Brightness.dark),
          localizationsDelegates: const [
            TransactionsLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          builder: (context, child) => BullAmountScope(
            snapshot: BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: hidden,
              isReady: true,
            ),
            writeUnit: (_) async => true,
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(800, 600),
                disableAnimations: true,
              ),
              child: child ?? const SizedBox.shrink(),
            ),
          ),
          home: TransactionPaymentStatus(
            data: TransactionPaymentStatusData(
              network: .bitcoin,
              direction: .outgoing,
              phase: .sending,
              progress: BullPaymentProgress(
                steps: ['Sending', 'Sent'],
                completed: 1,
              ),
              status: const TransactionPaymentText.text('You sold bitcoin'),
              statusLine: const TransactionPaymentText.text('Waiting'),
              explanation: const TransactionPaymentText.amountChanged(
                receivedSat: 100000,
                requestedSat: 125000,
                pay: false,
              ),
              amountSat: 100000,
              fiatAmount: (value: 1250.5, currency: 'CAD'),
            ),
            onClose: () {},
          ),
        ),
      );
      expect(find.text('Waiting'), findsOneWidget);
      final amount = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
      expect(amount.unit, 'CAD');
      expect(amount.amount == '1,250.50', !hidden);
      expect(amount.fiat, hidden ? null : '100,000 sats');
      expect(
        find.textContaining('100,000 sats instead of 125,000 sats'),
        hidden ? findsNothing : findsOneWidget,
      );
    });
  }
}
