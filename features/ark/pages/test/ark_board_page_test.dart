import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

ArkBoardPage _page({
  bool hidden = false,
  int net = 10000,
  int miner = 500,
  int ark = 40,
  int debit = 10500,
  ArkFiat? fiat,
}) => ArkBoardPage(
  data: ArkBoardData(
    busy: false,
    hidden: hidden,
    review: ArkBoardReviewData(
      netSats: BigInt.from(net),
      fiat: fiat,
      retryConfirm: false,
      failure: null,
      defaultSourceWallet: true,
      totalFeeSats: BigInt.from(miner + ark),
      minerFeeSats: BigInt.from(miner),
      arkFeeSats: BigInt.from(ark),
      totalDebitSats: BigInt.from(debit),
    ),
  ),
  onBack: () {},
  onConfirm: () {},
);

void main() {
  testWidgets('hidden amounts mask the fees and the total debit', (
    tester,
  ) async {
    await mountArk(tester, _page(hidden: true));
    expect(find.text('••••'), findsNWidgets(3));
    expect(find.textContaining('540'), findsNothing);
    expect(find.textContaining('10,500'), findsNothing);
    expect(find.byType(BullFeeSheet), findsNothing);
    await tester.tap(find.text('••••').at(1));
    await tester.pumpAndSettle();
    expect(find.byType(BullFeeSheet), findsOneWidget);
    expect(find.textContaining('500'), findsNothing);
    expect(find.textContaining('40 sats'), findsNothing);
  });

  testWidgets(
    'hidden amounts mask the net amount, its fiat and its semantics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await mountArk(
        tester,
        _page(
          hidden: true,
          net: 123333,
          debit: 123873,
          fiat: const ArkFiat(value: 12.33, currencyCode: 'USD'),
        ),
      );
      expect(find.textContaining('123,333'), findsNothing);
      expect(find.textContaining('12.33'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('123,333|12.33')), findsNothing);
      final hero = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
      expect(
        (hero.amount, hero.sign, hero.fiat),
        ('••••', BullAmountSign.none, null),
      );
      semantics.dispose();
    },
  );

  testWidgets('visible amounts show the net amount and its fiat', (
    tester,
  ) async {
    await mountArk(
      tester,
      _page(
        net: 123333,
        debit: 123873,
        fiat: const ArkFiat(value: 12.33, currencyCode: 'USD'),
      ),
    );
    expect(find.textContaining('123,333'), findsOneWidget);
    expect(find.textContaining('12.33'), findsOneWidget);
  });

  testWidgets('a zero fee is shown without a sign', (tester) async {
    await mountArk(tester, _page(miner: 0, ark: 0, debit: 10000));
    expect(find.textContaining('−0'), findsNothing);
    expect(find.text('0 SATS', findRichText: true), findsOneWidget);
  });

  for (final locale in arkAmountLocales) {
    testWidgets('amounts keep ASCII digits in $locale', (tester) async {
      await mountArk(
        tester,
        _page(net: 1234567, debit: 1235107),
        locale: locale,
      );
      final grouped = arkExpectedGrouping(locale, 1235107);
      expect(find.textContaining(grouped, findRichText: true), findsOneWidget);
    });
  }

  testWidgets('board review shows a resolved confirmation before invoking it', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkBoardPage(
        data: _page().data,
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
    expect(find.text('−540 SATS', findRichText: true), findsOneWidget);
    expect(find.bySemanticsLabel('Confirm'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Confirm'));
    expect(actions, 1);
  });
}
