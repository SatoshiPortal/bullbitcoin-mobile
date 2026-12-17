import 'package:bull_ui/pages.dart' show sendBalanceValue;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the Send balance has a 48 dp Android tap target', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: sendBalanceValue(
                '1,000 sats',
                const TextStyle(),
                () => taps++,
              ),
            ),
          ),
        ),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await tester.tap(find.bySemanticsLabel('1,000 sats'));
      expect(taps, 1);
    } finally {
      semantics.dispose();
    }
  });
}
