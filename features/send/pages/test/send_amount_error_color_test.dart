import 'package:bull_ui/bull_ui.dart'
    show BullThemeX, bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart' show testBullThemeData;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:send_pages/send_pages.dart';

void main() {
  testWidgets('send amount digits turn error colour when over balance', (
    tester,
  ) async {
    final controller = TextEditingController(text: '500000');
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.dark),
        localizationsDelegates: [
          SendLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: SendLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: sendAmountField(
              canonicalUnit: BitcoinUnit.sats,
              amountController: controller,
              bitcoinDisplayUnit: BitcoinUnit.sats,
              onBitcoinUnitChanged: (_) {},
              defaultCurrencyCode: null,
              currencies: const [],
              isLiquid: false,
              error: 'Insufficient balance',
            ),
          ),
        ),
      ),
    );

    final field = tester.widget<TextField>(find.byType(TextField));
    final context = tester.element(find.byType(TextField));
    expect(field.style?.color, context.bull.error);
    expect(find.text('Insufficient balance'), findsOneWidget);
  });
}
