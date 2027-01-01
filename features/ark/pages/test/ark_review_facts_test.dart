import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullScaffold;
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

ArkPaymentReviewSummary _summary({
  bool hidden = false,
  int net = 25000,
  int fee = 40,
  int debit = 25040,
}) => ArkPaymentReviewSummary(
  netSats: BigInt.from(net),
  fiat: null,
  destination: 'reviewed-destination',
  isInvoice: true,
  feeSats: BigInt.from(fee),
  totalDebitSats: BigInt.from(debit),
  hidden: hidden,
  onShare: () {},
);

void main() {
  testWidgets('a payment review shows signed fees and total', (tester) async {
    await mountArk(tester, BullScaffold(body: _summary()));
    expect(find.text('−40 SATS', findRichText: true), findsOneWidget);
    expect(find.text('−25,040 SATS', findRichText: true), findsOneWidget);
  });

  testWidgets('hidden amounts mask the hero, the fees and the total', (
    tester,
  ) async {
    await mountArk(tester, BullScaffold(body: _summary(hidden: true)));
    expect(find.textContaining('25'), findsNothing);
    expect(find.text('••••'), findsWidgets);
  });

  testWidgets('a zero fee is shown without a sign', (tester) async {
    await mountArk(tester, BullScaffold(body: _summary(fee: 0, debit: 25000)));
    expect(find.textContaining('−0'), findsNothing);
  });

  for (final locale in arkAmountLocales) {
    testWidgets('amounts keep ASCII digits in $locale', (tester) async {
      await mountArk(
        tester,
        BullScaffold(body: _summary(debit: 1234567)),
        locale: locale,
      );
      expect(
        find.textContaining(arkExpectedGrouping(locale, 1234567)),
        findsOneWidget,
      );
    });
  }
}
