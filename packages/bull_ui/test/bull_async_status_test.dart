import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show LinearProgressIndicator, MediaQuery, MediaQueryData, TextStyle;
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  for (final reducedMotion in [false, true]) {
    testWidgets(
      'progress uses the themed linear indicator and respects reduced motion $reducedMotion',
      (tester) async {
        await tester.pumpWidget(
          wrapWithTheme(
            MediaQuery(
              data: MediaQueryData(disableAnimations: reducedMotion),
              child: BullAsyncStatus.progress(
                label: 'Sending payment',
                color: testBullTheme.primary,
                textStyle: const TextStyle(),
              ),
            ),
          ),
        );
        expect(find.text('Sending payment'), findsOneWidget);
        expect(find.byType(BullShimmerLine), findsNothing);
        if (!reducedMotion) {
          final indicator = tester.widget<LinearProgressIndicator>(
            find.descendant(
              of: find.byType(BullFadingLinearProgress),
              matching: find.byType(LinearProgressIndicator),
            ),
          );
          expect(indicator.color, testBullTheme.primary);
          expect(
            indicator.backgroundColor,
            testBullTheme.surfaceContainerHighest,
          );
        }
        expect(
          find.byType(BullFadingLinearProgress),
          reducedMotion ? findsNothing : findsOneWidget,
        );
      },
    );
  }
}
