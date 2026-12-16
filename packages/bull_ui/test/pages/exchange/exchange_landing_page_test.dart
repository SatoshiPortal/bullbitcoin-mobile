import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('native landing names its controls and keeps sign-in fixed', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 460);
      addTearDown(tester.view.reset);
      var signIns = 0;
      var exits = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          home: ExchangeLandingPage(
            data: const ExchangeLandingData(
              brandName: 'BULL BITCOIN',
              heading: 'Connect your exchange account',
              benefits: ['Buy bitcoin', 'Set up recurring orders'],
              disclaimer: 'Availability depends on your country.',
              signInLabel: 'Sign in',
            ),
            onSignIn: () => signIns++,
            onExit: () => exits++,
          ),
        ),
      );

      expect(
        tester.getSemantics(find.text('Connect your exchange account')),
        isSemantics(label: 'Connect your exchange account', isHeader: true),
      );
      expect(find.text('Buy bitcoin'), findsOneWidget);
      final wordmark = tester.widget<Text>(find.text('BULL BITCOIN'));
      expect(wordmark.style?.fontSize, 64);
      expect(find.text('Set up recurring orders'), findsOneWidget);
      final signIn = find.bySemanticsLabel('Sign in');
      final back = find.byTooltip('Back');
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      final signInPosition = tester.getTopLeft(signIn);
      await tester.ensureVisible(
        find.text('Availability depends on your country.'),
      );
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
        greaterThan(0),
      );
      expect(tester.getTopLeft(signIn), signInPosition);

      await tester.tap(signIn);
      await tester.tap(back);
      expect(signIns, 1);
      expect(exits, 1);
    } finally {
      semantics.dispose();
    }
  });
}
