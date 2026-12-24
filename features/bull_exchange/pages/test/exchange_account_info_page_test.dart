import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAccountInfoPage,
        ExchangeLocalizations,
        ExchangeVerificationLevel;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('account info exposes the copy action at an accessible size', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var copies = 0;
    try {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            ExchangeLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          theme: ThemeData(extensions: testBullExtensions),
          home: ExchangeAccountInfoPage(
            onBack: () {},
            onCopy: () => copies++,
            info: (
              userNumber: '•••• 0042',
              verification: ExchangeVerificationLevel.identityVerified,
              email: 'demo@example.invalid',
              firstName: 'Demo',
              lastName: 'Account',
            ),
          ),
        ),
      );
      expect(find.text('•••• 0042'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(find.byTooltip('Back'));
      expect(copies, 0);
      expect(find.text('IDENTITY VERIFIED'), findsOneWidget);
      await tester.tap(find.byTooltip('Copy'));
      await tester.pump();
      expect(copies, 1);
      expect(find.byIcon(BullIcons.check), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byIcon(BullIcons.check), findsNothing);
      expect(find.byIcon(BullIcons.contentCopy), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });
}
