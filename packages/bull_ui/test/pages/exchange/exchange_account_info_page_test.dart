import 'package:bull_ui/pages.dart';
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
          localizationsDelegates: bullUiLocalizationsDelegates,
          theme: ThemeData(extensions: testBullExtensions),
          home: ExchangeAccountInfoPage(
            title: 'Account information',
            retryLabel: 'Retry',
            copyLabel: 'Copy',
            onBack: () {},
            fields: [
              (
                label: 'User number',
                value: '•••• 0042',
                onCopy: () => copies++,
              ),
            ],
          ),
        ),
      );
      expect(find.text('•••• 0042'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(find.byTooltip('Back'));
      expect(copies, 0);
      await tester.tap(find.byTooltip('Copy'));
      expect(copies, 1);
    } finally {
      semantics.dispose();
    }
  });
}
