import 'package:ark_pages/ark_pages.dart'
    show ArkPaymentCopy, ArkPaymentData, ArkPaymentPage, ArkPaymentPageStep;
import 'package:flutter/widgets.dart' show EditableText;
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets(
    'payment editing reports destination actions without any scanner service',
    (tester) async {
      var actions = 0;
      var scans = 0;
      final edits = <String>[];
      await mountArk(
        tester,
        ArkPaymentPage(
          data: const ArkPaymentData(
            step: ArkPaymentPageStep.address,
            editable: true,
            unavailable: false,
            scanFailed: false,
            failure: 'Check the address',
            amount: '',
            destination: 'ark-demo',
            balance: '200,000 sats',
          ),
          copy: const ArkPaymentCopy(
            send: 'Send',
            continueAction: 'Continue',
            unavailable: 'Unavailable',
            retry: 'Retry',
            recipientAddress: 'Recipient address',
            paymentAddressHint: 'Type or scan',
            paymentPaste: 'Paste',
            paymentScan: 'Scan',
            paymentClear: 'Clear',
            cameraUnavailable: 'Camera unavailable',
            title: 'Ark',
            satsUnit: 'sats',
            amountLabel: 'Amount',
            walletLabel: 'Wallet',
            balanceLabel: 'Balance',
            maxAmount: 'Max',
            maxPaymentUnavailable: 'Max unavailable',
            confirm: 'Confirm',
            loadingLabel: 'Loading Ark',
          ),
          fiat: null,
          review: const [],
          onBack: () {},
          onRetry: () {},
          onPaste: () {},
          onScan: () => scans++,
          onContinue: () => actions++,
          onAddress: edits.add,
          onAmount: (_) {},
        ),
      );
      expect(find.text('Check the address'), findsOneWidget);
      expect(find.bySemanticsLabel('Scan'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Scan'));
      expect(scans, 1);
      await tester.enterText(find.byType(EditableText), 'another-address');
      expect(edits, ['another-address']);
      expect(find.bySemanticsLabel('Continue'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      expect(actions, 1);
    },
  );
}
