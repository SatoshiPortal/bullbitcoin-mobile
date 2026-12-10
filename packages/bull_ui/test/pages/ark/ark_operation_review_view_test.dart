import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('review presents resolved fees and a named confirmation', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkOperationReviewView(
        data: const ArkOperationReviewData(
          loading: false,
          unavailable: false,
          canConfirm: true,
          failure: null,
          rows: [ArkInformationRowData(label: 'Fee', displayValue: '40 sats')],
        ),
        copy: const ArkOperationReviewCopy(
          title: 'Review',
          review: 'Retry review',
          confirm: 'Confirm',
          unavailable: 'Unavailable',
        ),
        header: const [],
        onBack: () {},
        onRetry: null,
        onConfirm: () => actions++,
      ),
    );
    expect(find.text('40 sats'), findsOneWidget);
    expect(find.bySemanticsLabel('Confirm'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    expect(actions, 1);
  });
}
