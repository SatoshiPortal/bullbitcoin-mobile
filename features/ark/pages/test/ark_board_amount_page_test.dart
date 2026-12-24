import 'package:ark_pages/ark_pages.dart'
    show ArkBoardAmountCopy, ArkBoardAmountData, ArkBoardAmountPage;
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
        data: const ArkBoardAmountData(
          available: '200,000 sats',
          amount: '1000',
          amountError: null,
          minimumText: 'Minimum: 1,000 sats',
          failure: null,
          minimumMissed: false,
          busy: false,
          inputDisabled: false,
          unavailable: false,
        ),
        copy: const ArkBoardAmountCopy(
          continueAction: 'Continue',
          boardToArk: 'Board to Ark',
          boardIntro: 'Move funds into Ark',
          availableOnchain: 'Available on-chain',
          amountToMove: 'Amount to move',
          satsUnit: 'sats',
          maxAmount: 'Max',
          nativeUnavailable: 'Unavailable',
          loadingLabel: 'Loading Ark…',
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
