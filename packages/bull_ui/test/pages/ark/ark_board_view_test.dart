import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('board review shows a resolved confirmation before invoking it', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkBoardView(
        data: const ArkBoardData(
          title: 'Board to Ark',
          busy: false,
          review: ArkBoardReviewData(
            title: 'Confirm Board',
            amount: '10,000 sats',
            confirm: 'Confirm',
            failure: null,
          ),
        ),
        facts: const [ArkReviewFact(label: 'Network fees', value: '540 sats')],
        onBack: () {},
        onConfirm: () => actions++,
        icon: null,
      ),
    );
    expect(find.text('10,000 sats'), findsOneWidget);
    expect(find.text('540 sats'), findsOneWidget);
    expect(find.bySemanticsLabel('Confirm'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    expect(actions, 1);
  });
}
