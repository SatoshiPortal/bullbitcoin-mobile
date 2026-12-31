import 'package:bull_ui/bull_ui.dart'
    show BullThemeX, bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart' show testBullThemeData;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:swap_pages/swap_pages.dart';

void main() {
  testWidgets('swap amount digits turn error colour on insufficient funds', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.dark),
        localizationsDelegates: [
          SwapLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: SwapLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SwapAmountField(
              canonicalUnit: BitcoinUnit.sats,
              inputText: '500000',
              readOnly: false,
              defaultCurrencyCode: null,
              isLiquid: false,
              isMax: false,
              maxLoading: false,
              maxAmountSat: BigInt.from(100000),
              currencies: const [],
              onEntryChanged: (_) {},
              error: const SwapAmountInsufficientFunds(),
            ),
          ),
        ),
      ),
    );

    final field = tester.widget<TextField>(find.byType(TextField));
    final context = tester.element(find.byType(TextField));
    expect(field.style?.color, context.bull.error);
    expect(
      find.text(SwapLocalizations.of(context).swapInsufficientFunds),
      findsOneWidget,
    );
  });
}
