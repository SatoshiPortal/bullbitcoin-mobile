import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show TextField;

import 'ark_test_app.dart';

void main() {
  testWidgets(
    'ark payment turns digits red only for amount failures, not general failures',
    (tester) async {
      ArkPaymentPage buildPage(ArkRequestFailure failure) => ArkPaymentPage(
        data: ArkPaymentData(
          step: ArkPaymentPageStep.amount,
          editable: true,
          unavailable: false,
          scanFailed: false,
          failure: failure,
          input: '500000',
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
      );

      await mountArk(
        tester,
        buildPage(
          const ArkRequestFailed('Insufficient balance', isAmountError: true),
        ),
      );
      var field = tester.widget<TextField>(find.byType(TextField));
      var context = tester.element(find.byType(TextField));
      expect(field.style?.color, context.bull.error);
      expect(find.text('Insufficient balance'), findsOneWidget);

      await mountArk(
        tester,
        buildPage(const ArkRequestFailed('Server unreachable')),
      );
      field = tester.widget<TextField>(find.byType(TextField));
      context = tester.element(find.byType(TextField));
      expect(field.style?.color, context.bull.text);
      expect(find.text('Server unreachable'), findsOneWidget);
    },
  );

  testWidgets(
    'ark board turns digits red only for amount issues, not general failures',
    (tester) async {
      ArkBoardAmountPage buildPage({
        ArkBoardAmountIssue? issue,
        String? failure,
      }) => ArkBoardAmountPage(
        data: ArkBoardAmountData(
          availableSats: BigInt.from(200000),
          hidden: false,
          input: '500000',
          issue: issue,
          amountError: null,
          minimumSats: null,
          failure: failure,
          minimumMissed: false,
          busy: false,
          inputDisabled: false,
          unavailable: false,
        ),
        fiat: null,
        onBack: () {},
        onContinue: null,
        onEdit: (_) {},
      );

      await mountArk(
        tester,
        buildPage(issue: ArkBoardAmountIssue.insufficient),
      );
      var field = tester.widget<TextField>(find.byType(TextField));
      var context = tester.element(find.byType(TextField));
      expect(field.style?.color, context.bull.error);

      await mountArk(tester, buildPage(failure: 'Broadcast failed'));
      field = tester.widget<TextField>(find.byType(TextField));
      context = tester.element(find.byType(TextField));
      expect(field.style?.color, context.bull.text);
      expect(find.text('Broadcast failed'), findsOneWidget);
    },
  );

  testWidgets(
    'ark receive turns digits red only for amount failures, not general failures',
    (tester) async {
      ArkReceivePage buildPage(ArkRequestFailure failure) => ArkReceivePage(
        data: ArkReceiveData(
          lightning: true,
          loading: false,
          destination: null,
          destinationKind: null,
          failure: failure,
          hidden: false,
        ),
        amountInput: ArkReceiveAmountField(
          input: '500000',
          readOnly: false,
          hasError: failure.concernsAmount,
          equivalent: null,
          onAmountChanged: (_) {},
        ),
        onBack: () {},
        onSelect: (_) {},
        onGenerate: () {},
      );

      await mountArk(tester, buildPage(const ArkRequestRejected()));
      var field = tester.widget<TextField>(find.byType(TextField));
      var context = tester.element(find.byType(TextField));
      expect(field.style?.color, context.bull.error);

      await mountArk(
        tester,
        buildPage(const ArkRequestFailed('Invoice generation failed')),
      );
      field = tester.widget<TextField>(find.byType(TextField));
      context = tester.element(find.byType(TextField));
      expect(field.style?.color, context.bull.text);
      expect(find.text('Invoice generation failed'), findsOneWidget);
    },
  );
}
