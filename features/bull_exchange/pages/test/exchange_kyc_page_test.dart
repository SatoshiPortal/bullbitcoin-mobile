import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeKycPage, ExchangeLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('KYC failure exposes named close and retry actions', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var closed = false;
    var retried = false;
    const message = 'Verification is unavailable.';
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: const [
            ExchangeLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          home: Scaffold(
            body: ExchangeKycPage.failure(
              message: message,
              onClose: () => closed = true,
              onRetry: () => retried = true,
            ),
          ),
        ),
      );

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(find.byTooltip('Close'));
      await tester.tap(find.text('Retry'));
      expect(closed, isTrue);
      expect(retried, isTrue);
    } finally {
      semantics.dispose();
    }
  });
}
