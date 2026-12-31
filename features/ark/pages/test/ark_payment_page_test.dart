import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountInput, BullCopyField, BullSpacing;
import 'package:flutter/widgets.dart'
    show EditableText, Locale, RichText, ValueChanged, Wrap;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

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
    String input = '',
    ArkRequestFailure? failure,
    ValueChanged<String>? onAmount,
  }) => ArkPaymentPage(
    data: ArkPaymentData(
      step: ArkPaymentPageStep.amount,
      editable: true,
      unavailable: false,
      scanFailed: false,
      failure: failure,
      input: input,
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
    onAmount: onAmount ?? (_) {},
  );

  testWidgets('pay forwards consecutive edits before the host rebuilds', (
    tester,
  ) async {
    final changes = <String>[];
    await mountArk(tester, amountPage(input: '100', onAmount: changes.add));
    await tester.showKeyboard(find.byType(EditableText));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '1000'),
    );
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '100'),
    );
    expect(changes, ['1000', '100']);
  });

  testWidgets(
    'the amount step uses hero amount, plain-text source, and pins Continue',
    (tester) async {
      await mountArk(
        tester,
        amountPage(fiat: const ArkFiat(value: 25, currencyCode: 'USD')),
      );
      expect(find.byType(BullCopyField), findsNothing);
      expect(find.text('Wallet:'), findsOneWidget);
      expect(find.text('Ark'), findsOneWidget);
      final amount = tester.widget<BullAmountInput>(
        find.byType(BullAmountInput),
      );
      expect(amount.hero, isTrue);
      expect(find.text('AMOUNT'), findsNothing);
      expect(find.text('≈ 25.00 USD'), findsOneWidget);
      expect(find.bySemanticsLabel('Max'), findsOneWidget);
      expect(
        find.text('Max requires a current payment fee quote.'),
        findsOneWidget,
      );
      final continueRect = tester.getRect(find.bySemanticsLabel('Continue'));
      final viewportHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(
        continueRect.bottom,
        moreOrLessEquals(viewportHeight - BullSpacing.md, epsilon: 1),
      );
    },
  );

  testWidgets('the balance follows the privacy setting', (tester) async {
    await mountArk(tester, amountPage(hidden: true));
    expect(find.textContaining('••••'), findsOneWidget);
    expect(find.textContaining('200,000'), findsNothing);
  });

  testWidgets(
    'the Ark Pay balance has a space while keeping separate text nodes',
    (tester) async {
      await mountArk(tester, amountPage(balance: 150000));
      final balance = find.text('150,000 sats');
      expect(balance, findsOneWidget);
      final row = find.ancestor(of: balance, matching: find.byType(Wrap)).first;
      final parts = tester
          .widgetList<RichText>(
            find.descendant(of: row, matching: find.byType(RichText)),
          )
          .map((text) => text.text.toPlainText())
          .toList();
      expect(parts, ['Balance: ', '150,000 sats', ' · ', 'MAX']);
      expect(parts.join(), 'Balance: 150,000 sats · MAX');
    },
  );

  testWidgets('pay keeps the focused amount above Continue through rejection', (
    tester,
  ) async {
    await mountArk(
      tester,
      amountPage(fiat: const ArkFiat(value: 25, currencyCode: 'USD')),
      size: arkKeyboardViewport,
    );
    await tester.showKeyboard(find.byType(EditableText));
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pumpAndSettle();
    expectArkAmountAboveAction(tester, 'Continue');
    await mountArk(
      tester,
      amountPage(failure: const ArkRequestFailed('Payment rejected')),
      size: arkKeyboardViewport,
    );
    await tester.pumpAndSettle();
    expect(find.text('Payment rejected'), findsOneWidget);
    expectArkAmountAboveAction(tester, 'Continue');
  });

  for (final grouped in [false, true]) {
    testWidgets(
      grouped
          ? 'pay: a grouped paste is refused and keeps the previous amount'
          : 'pay accepts a pasted sats amount as raw digits',
      (tester) async {
        final changes = <String>[];
        await mountArk(tester, amountPage(onAmount: changes.add));
        await tester.enterText(find.byType(EditableText), '42');
        await pasteArkAmount(tester, grouped ? '12,345' : '12345');
        expect(changes, grouped ? ['42'] : ['42', '12345']);
        expect(
          tester
              .widget<BullAmountInput>(find.byType(BullAmountInput))
              .amountController
              .text,
          grouped ? '42' : '12345',
        );
      },
    );
  }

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
