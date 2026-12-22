import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('account info exposes the copy action at an accessible size', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final copies = <String?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copies.add((call.arguments as Map)['text'] as String?);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: bullUiLocalizationsDelegates,
          theme: ThemeData(extensions: testBullExtensions),
          home: ExchangeAccountInfoPage(
            info: const (
              userNumber: '42042',
              verification: ExchangeVerificationLevel.identityVerified,
              email: 'demo@example.invalid',
              firstName: 'Demo',
              lastName: 'Account',
            ),
            loading: false,
            error: null,
            onRetry: null,
            onBack: () {},
          ),
        ),
      );
      expect(find.text('42042'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(find.byTooltip('Back'));
      expect(copies, isEmpty);
      expect(find.text('IDENTITY VERIFIED'), findsOneWidget);
      await tester.tap(find.byTooltip('Copy'));
      await tester.pump();
      expect(copies, ['42042']);
      expect(find.text('User number copied to clipboard'), findsOneWidget);
      expect(find.byIcon(BullIcons.check), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byIcon(BullIcons.check), findsNothing);
      expect(find.byIcon(BullIcons.contentCopy), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });
}
