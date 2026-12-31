import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountInput, BullCopyField, BullValueLink;
import 'package:flutter/widgets.dart' show EditableText, Locale;
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets(
    'payment editing reports destination actions without any scanner service',
    (tester) async {
      var scans = 0;
      final edits = <String>[];
      final continuedWith = <String>[];
      await mountArk(
        tester,
        ArkPaymentPage(
          data: ArkPaymentData(
            step: ArkPaymentPageStep.address,
            editable: true,
            unavailable: false,
            scanFailed: false,
            failure: const ArkRequestFailed('Check the address'),
            input: '',
            destination: 'ark-demo',
            balanceSats: BigInt.from(200000),
            hidden: false,
          ),
          fiat: null,
          review: const [],
          onBack: () {},
          onRetry: () {},
          onScan: () => scans++,
          onContinue: () => continuedWith.add(edits.last),
          onAddress: edits.add,
          onAmount: (_) {},
        ),
      );
      expect(find.text('Check the address'), findsOneWidget);
      expect(find.bySemanticsLabel('Scan'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Scan'));
      expect(scans, 1);
      await tester.enterText(find.byType(EditableText), 'another-address');
      await tester.enterText(find.byType(EditableText), 'another-addres');
      expect(edits, ['another-address', 'another-addres']);
      expect(find.bySemanticsLabel('Continue'), findsOneWidget);
      await tester.tap(find.text('CONTINUE'));
      expect(continuedWith, ['another-addres']);
    },
  );

  ArkPaymentPage amountPage({
    bool hidden = false,
    int balance = 200000,
    ArkFiat? fiat,
  }) => ArkPaymentPage(
    data: ArkPaymentData(
      step: ArkPaymentPageStep.amount,
      editable: true,
      unavailable: false,
      scanFailed: false,
      failure: null,
      input: '',
      destination: 'ark-demo',
      balanceSats: BigInt.from(balance),
      hidden: hidden,
    ),
    fiat: fiat,
    review: const [],
    onBack: () {},
    onRetry: () {},
    onScan: () {},
    onContinue: () {},
    onAddress: (_) {},
    onAmount: (_) {},
  );

  testWidgets('the amount step labels the source and aligns its fiat caption', (
    tester,
  ) async {
    await mountArk(
      tester,
      amountPage(fiat: const ArkFiat(value: 25, currencyCode: 'USD')),
    );
    final source = find.byType(BullCopyField);
    expect(
      find.descendant(of: source, matching: find.text('FROM')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: source, matching: find.text('Ark')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: source, matching: find.byType(BullValueLink)),
      findsNothing,
    );
    final equivalent = find.text('≈ 25.00 USD');
    expect(equivalent, findsOneWidget);
    expect(
      tester.getTopLeft(equivalent).dx,
      tester.getTopLeft(find.byType(BullAmountInput)).dx,
    );
  });

  testWidgets('the balance follows the privacy setting', (tester) async {
    await mountArk(tester, amountPage(hidden: true));
    expect(find.text('••••'), findsOneWidget);
    expect(find.textContaining('200,000'), findsNothing);
  });

  for (final locale in arkAmountLocales) {
    testWidgets('the balance keeps ASCII digits in $locale', (tester) async {
      await mountArk(tester, amountPage(balance: 1234567), locale: locale);
      expect(
        find.textContaining(arkExpectedGrouping(locale, 1234567)),
        findsOneWidget,
      );
    });
  }

  for (final (locale, text) in [
    (const Locale('en'), 'Check the destination and amount.'),
    (const Locale('fr'), 'Vérifiez la destination et le montant.'),
  ]) {
    testWidgets('a rejected request is worded by the page in $locale', (
      tester,
    ) async {
      await mountArk(
        tester,
        ArkPaymentPage(
          data: ArkPaymentData(
            step: ArkPaymentPageStep.address,
            editable: true,
            unavailable: false,
            scanFailed: false,
            failure: const ArkRequestRejected(),
            input: '',
            destination: 'ark-demo',
            balanceSats: BigInt.from(200000),
            hidden: false,
          ),
          fiat: null,
          review: const [],
          onBack: () {},
          onRetry: () {},
          onScan: () {},
          onContinue: () {},
          onAddress: (_) {},
          onAmount: (_) {},
        ),
        locale: locale,
      );
      expect(find.text(text), findsWidgets);
    });
  }
}
