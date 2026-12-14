import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('notice is absent by default and shown first when given', (
    tester,
  ) async {
    Widget buildView({Widget? notice, bool ready = false}) => MaterialApp(
      theme: ThemeData(
        extensions: testBullExtensions,
        textTheme: testBullTypography.toTextTheme(),
      ),
      localizationsDelegates: bullUiLocalizationsDelegates,
      supportedLocales: BullUiLocalizations.supportedLocales,
      home: SendPaymentView(
        title: 'Send',
        stepLabels: const ['Recipient', 'Amount', 'Confirm'],
        stepSemanticLabel: (i, label) => '${i + 1}: $label',
        notice: notice,
        recipientLabel: 'Recipient',
        recipient: const Text('Recipient field'),
        amountLabel: 'Amount',
        amount: const Text('Amount field'),
        balance: const Text('Balance 1,000 sats'),
        fromLabel: 'From',
        wallet: const Text('Post-Apocalypse'),
        maxLabel: 'MAX',
        settingsLabel: 'Advanced settings',
        continueLabel: 'Continue',
        recipientReady: ready,
        onBack: () {},
        onSettings: () {},
        onMax: () {},
        onContinue: () {},
      ),
    );

    await tester.pumpWidget(buildView());
    expect(find.text('ECC spends disabled.'), findsNothing);
    final defaultGap =
        tester.getTopLeft(find.text('Recipient').last).dy -
        tester.getBottomLeft(find.byType(BullStepBar)).dy;
    expect(defaultGap, closeTo(BullSpacing.md, 1));

    await tester.pumpWidget(
      buildView(notice: const Text('ECC spends disabled.'), ready: true),
    );
    final noticeRect = tester.getRect(find.text('ECC spends disabled.'));
    final labelRect = tester.getRect(find.text('Recipient').last);
    expect(noticeRect.bottom, lessThan(labelRect.top));
    expect(labelRect.top - noticeRect.bottom, closeTo(BullSpacing.md, 1));
    expect(tester.takeException(), isNull);
  });
}
