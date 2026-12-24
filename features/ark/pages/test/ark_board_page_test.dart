import 'package:bull_ui/bull_ui.dart';
import 'package:ark_pages/ark_pages.dart'
    show ArkBoardData, ArkBoardPage, ArkBoardReviewData;
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('the hidden net shows neither sign nor fiat', (tester) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    await mountArk(
      tester,
      ArkBoardPage(
        data: const ArkBoardData(
          title: 'Board to Ark',
          loadingLabel: 'Loading Ark',
          hidden: true,
          busy: false,
          review: ArkBoardReviewData(
            amount: '123,333',
            unit: 'sats',
            fiat: '~12.33 USD',
            confirm: 'Confirm',
            failure: null,
          ),
        ),
        facts: const [],
        onBack: () {},
        onConfirm: () {},
      ),
    );
    final hero = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
    expect(
      (hero.amount, hero.sign, hero.fiat),
      ('••••', BullAmountSign.none, null),
    );
    expect(find.bySemanticsLabel(RegExp(r'123,333|12\.33')), findsNothing);
  });

  testWidgets('board review shows a resolved confirmation before invoking it', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkBoardPage(
        data: const ArkBoardData(
          title: 'Board to Ark',
          loadingLabel: 'Loading Ark',
          busy: false,
          review: ArkBoardReviewData(
            amount: '10,000',
            unit: 'sats',
            confirm: 'Confirm',
            failure: null,
          ),
        ),
        facts: const [
          BullDetailsTableItem(
            label: 'Network fees',
            displayValue: '−540 sats',
          ),
        ],
        onBack: () {},
        onConfirm: () => actions++,
      ),
    );
    final hero = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
    expect(hero.status, isNull);
    expect(
      (hero.amount, hero.unit, hero.sign),
      ('10,000', 'sats', BullAmountSign.credit),
    );
    expect(find.text('−540 sats'), findsOneWidget);
    expect(find.bySemanticsLabel('Confirm'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Confirm'));
    expect(actions, 1);
  });
}
