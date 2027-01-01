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

  testWidgets('autoswap boxed balance and fee % turn digits red in error', (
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
        home: AutoSwapSettingsPage(
          loading: false,
          ready: true,
          onBack: () {},
          unit: BitcoinUnit.sats,
          onToggleUnit: () {},
          targetBalance: (
            value: '100',
            minimumSatsError: 1000,
            onChanged: (_) {},
          ),
          triggerBalance: (
            value: '2000',
            tooLowError: false,
            onChanged: (_) {},
          ),
          maximumFee: (value: '15', maximumPercentError: 10, onChanged: (_) {}),
          wallet: (
            value: 'w1',
            items: const [(value: 'w1', name: 'Wallet 1')],
            onChanged: (_) {},
          ),
        ),
      ),
    );

    final fields = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList();
    final context = tester.element(find.byType(AutoSwapSettingsPage));
    // Target balance (index 0) and max fee % (index 2) are in error; trigger (index 1) is not.
    expect(fields[0].style?.color, context.bull.error);
    expect(fields[1].style?.color, context.bull.text);
    expect(fields[2].style?.color, context.bull.error);
  });
}
