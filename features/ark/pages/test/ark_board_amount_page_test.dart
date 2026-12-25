import 'package:ark_pages/ark_pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('board amount shows the available funds and names Continue', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkBoardAmountPage(
        data: ArkBoardAmountData(
          availableSats: BigInt.from(200000),
          hidden: false,
          issue: null,
          input: '1000',
          amountError: null,
          minimumSats: 1000,
          failure: null,
          minimumMissed: false,
          busy: false,
          inputDisabled: false,
          unavailable: false,
        ),
        fiat: null,
        onBack: () {},
        onContinue: () => actions++,
        onEdit: (_) {},
      ),
    );
    expect(find.text('200,000 sats'), findsOneWidget);
    expect(find.text('Minimum: 1,000 sats'), findsOneWidget);
    expect(find.bySemanticsLabel('Continue'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Continue'));
    expect(actions, 1);
  });
}
