import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/widgets.dart' show MediaQueryData, TextScaler;
import 'package:flutter_test/flutter_test.dart';

import '../test_app.dart';

void main() {
  for (final factor in [1.0, 1.5, 2.0]) {
    testWidgets(
      'BullAddressGrid renders and measures with matching clamped scaler at ${factor}x',
      (tester) async {
        const address = 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh';
        final expectedScale = factor.clamp(1.0, 1.6);

        await tester.pumpWidget(
          wrapWithTheme(
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(factor)),
              child: const Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: 320, child: BullAddressGrid(address)),
              ),
            ),
          ),
        );

        final texts = tester.widgetList<Text>(find.byType(Text)).toList();
        expect(texts, isNotEmpty);
        expect(texts.map((t) => t.textSpan!.toPlainText()).join(), address);
        for (final text in texts) {
          if (factor > 1.0) {
            expect(text.textScaler, isNot(TextScaler.noScaling));
          }
          expect(text.textScaler?.scale(14), closeTo(14 * expectedScale, 0.01));
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
