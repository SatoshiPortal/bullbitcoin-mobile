import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionPaymentStatus,
        TransactionPaymentStatusData,
        TransactionsLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullPaymentProgress, bullUiLocalizationsDelegates;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('pending status displays the supplied progress and closes', (
    tester,
  ) async {
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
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
              status: 'Pending in the mempool',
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
}
