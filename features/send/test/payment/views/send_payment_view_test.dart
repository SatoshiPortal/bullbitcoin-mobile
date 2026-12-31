// Keep Send tests independent of the application namespace.
import 'package:send_pages/send_pages.dart'
    show SendLocalizations, SendPaymentPage;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  Widget page({
    bool ready = false,
    VoidCallback? onContinue,
    FocusNode? focus,
    String? summary,
  }) {
    final controller = TextEditingController(text: '1000');
    addTearDown(controller.dispose);
    return MaterialApp(
      theme: ThemeData(
        extensions: testBullExtensions,
        textTheme: testBullTypography.toTextTheme(),
      ),
      localizationsDelegates: const [
        SendLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      supportedLocales: BullUiLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => SendPaymentPage(
          recipient: const Text('Recipient editor'),
          amount: (
            canonicalUnit: BitcoinUnit.sats,
            controller: controller,
            currencyCode: null,
            currencies: const [],
            isLiquid: false,
            fixedByRequest: false,
            issue: null,
            focusNode: focus,
            onEntryChanged: null,
            isMax: false,
            maxLoading: false,
            maxAmountSat: null,
          ),
          balanceSat: 1250000,
          walletId: 'test',
          wallets: const [(id: 'test', label: 'Wallet picker', liquid: false)],
          unit: BitcoinUnit.sats,
          onUnitChanged: (_) {},
          onWalletChanged: null,
          onBack: () {},
          onSettings: () {},
          onMax: () {},
          onContinue: onContinue,
          recipientReady: ready,
          recipientAddress: summary,
          isBusy: false,
          showSettings: true,
          showMax: true,
        ),
      ),
    );
  }

  testWidgets('recipient gates amount and Continue on one page', (
    tester,
  ) async {
    var continued = false;
    await tester.pumpWidget(page());
    // Before a recipient there is only To: no amount and no wallet.
    expect(find.text('TO'), findsNothing);
    expect(find.text('FROM'), findsNothing);
    final editor = find.byType(BullAmountInput);
    expect(editor, findsNothing);
    expect(tester.widget<BullButton>(find.byType(BullButton)).disabled, isTrue);
    expect(continued, isFalse);
    await tester.pumpWidget(
      page(
        ready: true,
        onContinue: () => continued = true,
        summary: 'bc1qaqccyl',
      ),
    );
    // The checked recipient replaces the editable destination.
    expect(find.text('Recipient editor'), findsNothing);
    final recipient = find.byType(BullCopyField);
    final label = find.descendant(of: recipient, matching: find.text('TO'));
    final address = find.descendant(
      of: recipient,
      matching: find.text('bc1qaqccyl'),
    );
    expect(find.text('TO'), findsOneWidget);
    expect(tester.getRect(recipient).contains(tester.getCenter(label)), isTrue);
    expect(
      tester.getBottomLeft(label).dy,
      lessThan(tester.getTopLeft(address).dy),
    );
    expect(find.bySemanticsLabel('To, bc1qaqccyl'), findsOneWidget);
    expect(editor, findsOneWidget);
    // Max is a link after the balance, under the amount.
    final maxAction = find.ancestor(
      of: find.text('MAX'),
      matching: find.byType(BullInlineTextButton),
    );
    expect(maxAction, findsOneWidget);
    expect(
      tester.getTopLeft(maxAction).dy,
      greaterThan(tester.getBottomLeft(editor).dy),
    );
    // To, then the amount, then the paying wallet.
    expect(
      tester.getTopLeft(editor).dy,
      greaterThan(tester.getBottomLeft(recipient).dy),
    );
    expect(
      tester.getTopLeft(find.text('Wallet picker')).dy,
      greaterThan(tester.getBottomLeft(editor).dy),
    );
    await tester.tap(find.bySemanticsLabel('Next'));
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
    await tester.pumpWidget(page(ready: true, focus: focus));
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    await tester.tap(find.text('Wallet picker'));
    await tester.pump();
    expect(focus.hasFocus, isFalse);
  });
}
