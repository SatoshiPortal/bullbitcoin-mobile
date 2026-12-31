import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullWalletBadge, BullWalletBadgeKind;
import 'package:flutter/widgets.dart'
    show EditableText, Locale, TextEditingController, ValueChanged;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import 'ark_test_app.dart';

void main() {
  late TextEditingController amount;
  setUp(() => amount = TextEditingController());
  tearDown(() => amount.dispose());

  testWidgets(
    'payment editing reports destination actions without any scanner service',
    (tester) async {
      var actions = 0;
      var scans = 0;
      final edits = <String>[];
      await mountArk(
        tester,
        ArkPaymentPage(
          data: ArkPaymentData(
            step: ArkPaymentPageStep.address,
            editable: true,
            unavailable: false,
            scanFailed: false,
            failure: const ArkRequestFailed('Check the address'),
            amount: amount,
            destination: 'ark-demo',
            balanceSats: BigInt.from(200000),
            hidden: false,
          ),
          review: const [],
          onBack: () {},
          onRetry: () {},
          onPaste: () {},
          onScan: () => scans++,
          onContinue: () => actions++,
          onAddress: edits.add,
          onAmount: (_) {},
          onUnit: (_) {},
        ),
      );
      expect(find.text('Check the address'), findsOneWidget);
      expect(find.bySemanticsLabel('Scan'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Scan'));
      expect(scans, 1);
      await tester.enterText(find.byType(EditableText), 'another-address');
      expect(edits, ['another-address']);
      expect(find.bySemanticsLabel('Continue'), findsOneWidget);
      await tester.tap(find.text('CONTINUE'));
      expect(actions, 1);
    },
  );

  ArkPaymentPage amountPage({
    bool hidden = false,
    int balance = 200000,
    bool fixed = false,
    BitcoinUnit unit = BitcoinUnit.sats,
    ValueChanged<BigInt?>? onAmount,
  }) => ArkPaymentPage(
    data: ArkPaymentData(
      step: ArkPaymentPageStep.amount,
      editable: true,
      unavailable: false,
      scanFailed: false,
      failure: null,
      amount: amount,
      amountFixed: fixed,
      unit: unit,
      destination: 'ark-demo',
      balanceSats: BigInt.from(balance),
      hidden: hidden,
    ),
    review: const [],
    onBack: () {},
    onRetry: () {},
    onPaste: () {},
    onScan: () {},
    onContinue: () {},
    onAddress: (_) {},
    onAmount: onAmount ?? (_) {},
    onUnit: (_) {},
  );

  testWidgets('the balance follows the privacy setting', (tester) async {
    await mountArk(tester, amountPage(hidden: true));
    expect(find.textContaining('200,000'), findsNothing);
    await mountArk(tester, amountPage());
    expect(find.textContaining('200,000'), findsOneWidget);
  });

  testWidgets('the amount is paid from Ark and typed in sats', (tester) async {
    final typed = <BigInt?>[];
    await mountArk(tester, amountPage(onAmount: typed.add));
    expect(
      tester.widget<BullWalletBadge>(find.byType(BullWalletBadge)).kind,
      BullWalletBadgeKind.ark,
    );
    await tester.enterText(find.byType(EditableText), '1500');
    await tester.pump();
    expect(typed, [BigInt.from(1500)]);
    expect(amount.text, '1500');
  });

  testWidgets('an amount typed in BTC is reported in sats', (tester) async {
    final typed = <BigInt?>[];
    await mountArk(
      tester,
      amountPage(unit: BitcoinUnit.btc, onAmount: typed.add),
    );
    await tester.enterText(find.byType(EditableText), '0.00001');
    await tester.pump();
    expect(typed.last, BigInt.from(1000));
    expect(amount.text, '1000');
  });

  testWidgets('an amount the invoice names cannot be typed over', (
    tester,
  ) async {
    amount.text = '17000';
    await mountArk(tester, amountPage(fixed: true));
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).readOnly,
      isTrue,
    );
  });

  testWidgets('Next stays above the keyboard', (tester) async {
    await mountArk(tester, amountPage());
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(
      tester.getBottomRight(find.text('NEXT')).dy,
      lessThanOrEqualTo(844 - 336),
    );
  });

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
            amount: amount,
            destination: 'ark-demo',
            balanceSats: BigInt.from(200000),
            hidden: false,
          ),
          review: const [],
          onBack: () {},
          onRetry: () {},
          onPaste: () {},
          onScan: () {},
          onContinue: () {},
          onAddress: (_) {},
          onAmount: (_) {},
          onUnit: (_) {},
        ),
        locale: locale,
      );
      expect(find.text(text), findsWidgets);
    });
  }
}
