// Keep Send tests independent of the application namespace.
import 'package:bull_ui/pages.dart' show SendPaymentPage;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget page({
    bool ready = false,
    VoidCallback? onContinue,
    Widget amount = const Text('Amount editor'),
    Widget? summary,
  }) => MaterialApp(
    theme: ThemeData(
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    localizationsDelegates: bullUiLocalizationsDelegates,
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Builder(
      builder: (context) => SendPaymentPage(
        title: 'Send',
        recipientLabel: 'To',
        recipient: const Text('Recipient editor'),
        amountLabel: 'Amount',
        amount: amount,
        balance: const Text('Balance 1,250,000 sats'),
        fromLabel: 'From',
        wallet: const Text('Wallet picker'),
        maxLabel: 'MAX',
        settingsLabel: 'Advanced settings',
        continueLabel: 'Continue',
        onBack: () {},
        onSettings: () {},
        onMax: () {},
        onContinue: onContinue,
        recipientReady: ready,
        recipientSummary: summary,
      ),
    ),
  );

  testWidgets('recipient gates amount and Continue on one page', (
    tester,
  ) async {
    var continued = false;
    await tester.pumpWidget(page());
    // Before a recipient there is only To: no amount and no wallet.
    expect(find.text('TO'), findsOneWidget);
    expect(find.text('FROM'), findsNothing);
    expect(find.text('Amount editor'), findsNothing);
    expect(tester.widget<BullButton>(find.byType(BullButton)).disabled, isTrue);
    expect(continued, isFalse);
    await tester.pumpWidget(
      page(
        ready: true,
        onContinue: () => continued = true,
        summary: const Text('To bc1qaq…ccyl'),
      ),
    );
    // Prototype `s-amount`: a "To …" line replaces the recipient field.
    expect(find.text('Recipient editor'), findsNothing);
    expect(find.text('TO'), findsNothing);
    expect(find.text('Amount editor'), findsOneWidget);
    // Max is a link after the balance, under the amount.
    final maxAction = find.ancestor(
      of: find.text('MAX'),
      matching: find.byType(BullInlineTextButton),
    );
    expect(maxAction, findsOneWidget);
    expect(
      tester.getTopLeft(maxAction).dy,
      greaterThan(tester.getBottomLeft(find.text('Amount editor')).dy),
    );
    // To, then the amount, then the paying wallet.
    expect(
      tester.getTopLeft(find.text('Amount editor')).dy,
      greaterThan(tester.getBottomLeft(find.text('To bc1qaq…ccyl')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Wallet picker')).dy,
      greaterThan(tester.getBottomLeft(find.text('Amount editor')).dy),
    );
    await tester.tap(find.bySemanticsLabel('Continue'));
    expect(continued, isTrue);
  });

  testWidgets('keyboard hides settings while Continue remains above it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Advanced settings live on the recipient step (prototype `s-manual`).
    await tester.pumpWidget(page(onContinue: () {}));
    expect(find.bySemanticsLabel('Advanced settings'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Advanced settings'), findsNothing);
    expect(tester.getBottomLeft(find.text('CONTINUE')).dy, lessThan(544));
    expect(tester.takeException(), isNull);

    // The amount step ends on From and its button (prototype `s-amount`).
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpWidget(page(ready: true, onContinue: () {}));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Advanced settings'), findsNothing);
  });

  testWidgets('tapping outside the amount closes the keyboard', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      page(ready: true, amount: TextField(focusNode: focus)),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    await tester.tap(find.text('Wallet picker'));
    await tester.pump();
    expect(focus.hasFocus, isFalse);
  });
}
