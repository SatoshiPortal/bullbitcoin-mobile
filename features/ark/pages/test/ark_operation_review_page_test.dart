import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('review presents resolved fees and a named confirmation', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkOperationReviewPage(
        data: const ArkOperationReviewData(
          isPayment: false,
          loading: false,
          unavailable: false,
          canConfirm: true,
          failure: null,
          rows: [BullDetailsTableItem(label: 'Fee', displayValue: '40 sats')],
        ),
        header: const [],
        onBack: () {},
        onRetry: null,
        onConfirm: () => actions++,
      ),
    );
    expect(find.text('40 sats'), findsOneWidget);
    expect(find.bySemanticsLabel('Confirm'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Confirm'));
    expect(actions, 1);
  });

  for (final (isPayment, title) in [(true, 'Send'), (false, 'Review')]) {
    for (final (loading, failure) in [(true, null), (false, 'Refused')]) {
      testWidgets('the $title title holds while loading=$loading', (
        tester,
      ) async {
        await mountArk(
          tester,
          ArkOperationReviewPage(
            data: ArkOperationReviewData(
              isPayment: isPayment,
              loading: loading,
              unavailable: false,
              canConfirm: false,
              failure: failure,
              rows: const [],
            ),
            header: const [],
            onBack: () {},
            onRetry: null,
            onConfirm: null,
          ),
        );
        expect(tester.widget<BullTopBar>(find.byType(BullTopBar)).title, title);
      });
    }
  }
}
