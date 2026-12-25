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
}
