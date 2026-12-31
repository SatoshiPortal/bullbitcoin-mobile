import 'package:bull_ui/bull_ui.dart'
    show BullThemeX, bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart' show testBullThemeData;
import 'package:exchange_pages/exchange_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'exchange order amount digits turn error colour with muted unit',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(Brightness.dark),
          localizationsDelegates: [
            ExchangeLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          supportedLocales: ExchangeLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  ExchangeOrderAmountInput(
                    draftText: '120.00',
                    code: 'CAD',
                    decimals: 2,
                    error: true,
                  ),
                  ExchangeAmountCaption(
                    error: 'More than your balance of 120.00 CAD',
                    text: 'of 120.00 CAD',
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final field = tester.widget<TextField>(find.byType(TextField));
      final context = tester.element(find.byType(TextField));
      expect(field.style?.color, context.bull.error);
      final unit = tester.widget<Text>(find.text('CAD'));
      expect(unit.style?.color, context.bull.textMuted);
      expect(find.text('More than your balance of 120.00 CAD'), findsOneWidget);
    },
  );
}
