import 'package:bull_ui/bull_ui.dart';
import 'package:ark_pages/ark_pages.dart'
    show ArkOperationReviewCopy, ArkOperationReviewData, ArkOperationReviewPage;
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
          loading: false,
          unavailable: false,
          canConfirm: true,
          failure: null,
          rows: [BullDetailsTableItem(label: 'Fee', displayValue: '40 sats')],
        ),
        copy: const ArkOperationReviewCopy(
          title: 'Review',
          review: 'Retry review',
          confirm: 'Confirm',
          unavailable: 'Unavailable',
          loadingLabel: 'Loading Ark',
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
}
