import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

void main() {
  testWidgets('an empty request invites an amount and marks it optional', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        BullAmountRequestField(
          sats: null,
          addLabel: 'Add an amount',
          optionalLabel: 'Optional',
          editLabel: 'Edit',
          onTap: () => taps++,
        ),
      ),
    );
    expect(find.text('ADD AN AMOUNT'), findsOneWidget);
    expect(find.text('Optional'), findsOneWidget);
    expect(find.text('EDIT'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Add an amount'));
    expect(taps, 1);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });

  testWidgets('a set request shows its amount with Edit', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      wrapWithTheme(
        BullAmountRequestField(
          sats: 25000,
          addLabel: 'Add an amount',
          optionalLabel: 'Optional',
          editLabel: 'Edit',
          onTap: () {},
        ),
      ),
    );
    expect(find.text('Add an amount'), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'^Edit')), findsOneWidget);
    expect(find.byType(BullAmount), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the large amount flips between bitcoin and its currency', (
    tester,
  ) async {
    final canonical = TextEditingController(text: '1000');
    addTearDown(canonical.dispose);
    await tester.pumpWidget(
      wrapWithTheme(
        BullAmountInput(
          canonicalUnit: BitcoinUnit.sats,
          bitcoinDisplayUnit: BitcoinUnit.sats,
          amountController: canonical,
          hero: true,
          defaultCurrencyCode: 'CAD',
          currencies: [
            BullAmountCurrency(
              code: 'CAD',
              decimals: 2,
              price: 125000,
              priceAt: DateTime.utc(2026, 12, 16),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    final flip = find.bySemanticsLabel('Enter amount in CAD');
    expect(flip, findsOneWidget);
    await tester.tap(flip);
    await tester.pump();
    expect(find.bySemanticsLabel('Enter amount in Bitcoin'), findsOneWidget);
    // Flipping never changes the amount itself.
    expect(canonical.text, '1000');
  });

  testWidgets('without the currency button the code still opens the choice', (
    tester,
  ) async {
    final canonical = TextEditingController(text: '1000');
    addTearDown(canonical.dispose);
    await tester.pumpWidget(
      wrapWithTheme(
        BullAmountInput(
          canonicalUnit: BitcoinUnit.sats,
          bitcoinDisplayUnit: BitcoinUnit.sats,
          amountController: canonical,
          framed: true,
          showCurrencyMenu: false,
          defaultCurrencyCode: 'CAD',
          currencies: [
            BullAmountCurrency(
              code: 'CAD',
              decimals: 2,
              price: 125000,
              priceAt: DateTime.utc(2026, 12, 16),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(BullFieldAction), findsNothing);
    await tester.tap(find.bySemanticsLabel('Currency: Bitcoin'));
    await tester.pumpAndSettle();
    expect(find.text('Enter amount in'), findsOneWidget);
  });
}
