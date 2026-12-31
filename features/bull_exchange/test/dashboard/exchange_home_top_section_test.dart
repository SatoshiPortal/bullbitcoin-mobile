import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/dashboard/exchange_home_top_section.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('hides primary and secondary balances from text and semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    const top = ExchangeHomeTopSection(
      actions: SizedBox.shrink(),
      balances: [
        UserBalance(amount: 12345.67, currencyCode: 'CAD'),
        UserBalance(amount: 98765, currencyCode: 'USD'),
      ],
      currency: 'CAD',
    );

    Future<void> mount(bool? hidden) => tester.pumpWidget(
      wrapWithTheme(
        hidden == null
            ? top
            : BullAmountScope(
                snapshot: BullAmountSnapshot(
                  unit: .sats,
                  hideAmounts: hidden,
                  isReady: true,
                ),
                writeUnit: (_) async => true,
                child: top,
              ),
        localizationsDelegates: const [ExchangeLocalizations.delegate],
      ),
    );

    for (final hidden in [null, false, true]) {
      await mount(hidden);
      for (final amount in ['12,345', '98,765']) {
        final expected = hidden == true ? findsNothing : findsWidgets;
        expect(find.textContaining(amount), expected);
        expect(find.bySemanticsLabel(RegExp(amount)), expected);
      }
    }
    semantics.dispose();
  });

  Future<void> mountTop(
    WidgetTester tester, {
    required List<UserBalance> balances,
    String currency = 'USD',
  }) => tester.pumpWidget(
    wrapWithTheme(
      ExchangeHomeTopSection(
        actions: const SizedBox.shrink(),
        balances: balances,
        currency: currency,
      ),
      localizationsDelegates: const [ExchangeLocalizations.delegate],
    ),
  );

  const usd = UserBalance(amount: 20, currencyCode: 'USD');
  const cad = UserBalance(amount: 1.4, currencyCode: 'CAD');

  testWidgets('a tapped balance trades places with the main one', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await mountTop(tester, balances: const [usd, cad]);
    expect(find.text('20.00'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('CAD balance, 1'));
    await tester.pump();
    expect(find.text('1.40'), findsOneWidget);
    expect(find.text('CAD 1'), findsNothing);

    // A refresh keeps the choice.
    await mountTop(
      tester,
      balances: const [
        usd,
        UserBalance(amount: 3, currencyCode: 'CAD'),
      ],
    );
    expect(find.text('3.00'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('USD balance, 20'));
    await tester.pump();
    expect(find.text('20.00'), findsOneWidget);
    expect(find.text('CAD 3'), findsOneWidget);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('the choice ends with its balance or a new account currency', (
    tester,
  ) async {
    await mountTop(tester, balances: const [usd, cad]);
    await tester.tap(find.text('CAD 1'));
    await tester.pump();
    await mountTop(tester, balances: const [usd]);
    expect(find.text('20.00'), findsOneWidget);
    // The balance coming back does not bring the choice back.
    await mountTop(tester, balances: const [usd, cad]);
    expect(find.text('20.00'), findsOneWidget);

    const eur = UserBalance(amount: 7, currencyCode: 'EUR');
    await mountTop(tester, balances: const [usd, cad, eur], currency: 'EUR');
    expect(find.text('7.00'), findsOneWidget);
  });

  testWidgets('+N lists every balance and shows the picked one', (
    tester,
  ) async {
    await mountTop(
      tester,
      balances: const [
        usd,
        cad,
        UserBalance(amount: 317, currencyCode: 'EUR'),
        UserBalance(amount: 8862, currencyCode: 'MXN'),
        UserBalance(amount: 500, currencyCode: 'CRC'),
      ],
    );
    expect(find.text('CRC 500'), findsNothing);
    await tester.tap(find.text('+1'));
    await tester.pumpAndSettle();
    for (final code in ['USD', 'CAD', 'EUR', 'MXN', 'CRC']) {
      expect(find.text('$code balance'), findsOneWidget);
    }
    await tester.tap(find.text('CRC balance'));
    await tester.pumpAndSettle();
    expect(find.text('500.00'), findsOneWidget);
    expect(find.text('USD 20'), findsOneWidget);
  });

  testWidgets('the main balance takes the place of the tapped one', (
    tester,
  ) async {
    List<String> row() => [
      for (final badge in tester.widgetList<BullBadge>(find.byType(BullBadge)))
        badge.label,
    ];
    await mountTop(
      tester,
      currency: 'CRC',
      balances: const [
        usd,
        cad,
        UserBalance(amount: 317, currencyCode: 'EUR'),
        UserBalance(amount: 8862, currencyCode: 'MXN'),
        UserBalance(amount: 500, currencyCode: 'CRC'),
      ],
    );
    expect(row(), ['USD 20', 'CAD 1', 'EUR 317', '+1']);

    await tester.tap(find.text('CAD 1'));
    await tester.pump();
    expect(row(), ['USD 20', 'CRC 500', 'EUR 317', '+1']);

    await tester.tap(find.text('USD 20'));
    await tester.pump();
    expect(row(), ['CAD 1', 'CRC 500', 'EUR 317', '+1']);

    // From the list, the old main stays in the row.
    await tester.tap(find.text('+1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MXN balance'));
    await tester.pumpAndSettle();
    expect(find.text('8,862.00'), findsOneWidget);
    expect(row(), ['USD 20', 'CAD 1', 'CRC 500', '+1']);
  });
}
