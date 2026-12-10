import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullPaymentProgress, bullUiLocalizationsDelegates;
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('pending status displays the supplied progress and closes', (
    tester,
  ) async {
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: bullUiLocalizationsDelegates,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            disableAnimations: true,
          ),
          child: TransactionPaymentStatusView(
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

  for (final expired in [false, true]) {
    testWidgets('pending details keep the reviewed facts (expired: $expired)', (
      tester,
    ) async {
      var retries = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          home: PendingTransactionView(
            data: PendingTransactionData(
              title: 'Transaction details',
              waitExpiredMessage: expired
                  ? 'The wallet is still waiting.'
                  : null,
            ),
            onClose: () {},
            status: const Text('Send'),
            amount: const Text('125,000 sats'),
            details: const Text('Reviewed recipient'),
            retryLabel: 'Retry',
            onRetry: expired ? () => retries++ : null,
          ),
        ),
      );
      expect(find.text('Reviewed recipient'), findsOneWidget);
      expect(find.text('125,000 sats'), findsOneWidget);
      expect(
        find.text('The wallet is still waiting.'),
        expired ? findsOneWidget : findsNothing,
      );
      final retry = find.text('Retry');
      if (expired) {
        await tester.tap(retry);
        expect(retries, 1);
      } else {
        expect(retry, findsNothing);
      }
    });
  }
}
