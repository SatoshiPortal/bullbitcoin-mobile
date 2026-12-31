import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAccountInfoPage,
        ExchangeLocalizations,
        ExchangeVerificationLevel;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('account info copies the user number from the value itself', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final copied = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text']);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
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
      expect(copied, isEmpty);
      expect(find.text('IDENTITY VERIFIED'), findsOneWidget);
      expect(find.byIcon(BullIcons.contentCopy), findsNothing);
      await tester.longPress(find.text('•••• 0042'));
      await tester.pump();
      expect(copied, ['•••• 0042']);
      await tester.pump(const Duration(seconds: 5));
    } finally {
      semantics.dispose();
    }
  });
}
