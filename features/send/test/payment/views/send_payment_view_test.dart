// Keep Send tests independent of the application namespace.
import 'package:bull_ui/pages.dart' show SendPaymentPage;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  Widget page({
    bool ready = false,
    VoidCallback? onContinue,
    TextEditingController? controller,
    FocusNode? focusNode,
  }) => MaterialApp(
    theme: ThemeData(
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    localizationsDelegates: bullUiLocalizationsDelegates,
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Builder(
      builder: (context) => SendPaymentPage(
        recipient: const Text('Recipient editor'),
        amount: (
          canonicalUnit: BitcoinUnit.sats,
          controller: controller,
          initialSat: 1234,
          currencyCode: null,
          currencies: const [],
          isLiquid: false,
          fixedByRequest: false,
          error: null,
          focusNode: focusNode,
          onEntryChanged: null,
          isMax: false,
          maxLoading: false,
          maxAmountSat: null,
        ),
        unit: BitcoinUnit.sats,
        onUnitChanged: (_) {},
        balanceSat: 1250000,
        walletId: 'w1',
        wallets: const [(id: 'w1', label: 'Wallet picker')],
        onWalletChanged: null,
        onBack: () {},
        onSettings: () {},
        onMax: () {},
        onContinue: onContinue,
        recipientReady: ready,
      ),
    ),
  );

  testWidgets('recipient gates amount and Continue on one page', (
    tester,
  ) async {
    var continued = false;
    await tester.pumpWidget(page());
    expect(find.text('Amount'), findsOneWidget, reason: 'only the step bar');
    expect(find.text('From'), findsNothing);
    expect(find.byType(BullAmountInput), findsNothing);
    expect(tester.widget<BullButton>(find.byType(BullButton)).disabled, isTrue);
    expect(continued, isFalse);
    await tester.pumpWidget(
      page(ready: true, onContinue: () => continued = true),
    );
    expect(find.text('Recipient editor'), findsOneWidget);
    expect(find.byType(BullAmountInput), findsOneWidget);
    final maxAction = find.ancestor(
      of: find.text('MAX'),
      matching: find.byType(BullFieldAction),
    );
    expect(
      tester.getBottomRight(maxAction).dx,
      tester.view.physicalSize.width / tester.view.devicePixelRatio - 24,
    );
    expect(
      tester.getTopLeft(find.text('From')).dy,
      greaterThan(tester.getBottomLeft(find.text('Recipient editor')).dy),
    );
    expect(
      tester.getBottomLeft(find.text('Wallet picker')).dy,
      lessThan(tester.getTopLeft(find.text('Amount').last).dy),
    );
    await tester.tap(find.text('Continue'));
    expect(continued, isTrue);
  });

  testWidgets('keyboard hides settings while Continue remains above it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(page(ready: true, onContinue: () {}));
    expect(find.text('Advanced settings'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(find.text('Advanced settings'), findsNothing);
    expect(tester.getBottomLeft(find.text('Continue')).dy, lessThan(544));
    expect(
      tester.getBottomLeft(find.text('1,250,000 sats')).dy,
      lessThan(tester.getTopLeft(find.text('Continue')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping outside the amount closes the keyboard', (tester) async {
    final focus = FocusNode();
    final controller = TextEditingController(text: '1234');
    addTearDown(focus.dispose);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      page(ready: true, controller: controller, focusNode: focus),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    await tester.tap(find.text('From'));
    await tester.pump();
    expect(focus.hasFocus, isFalse);
  });
}
