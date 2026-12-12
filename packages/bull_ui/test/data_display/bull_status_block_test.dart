import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('exposes a status heading and a separate named action', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    var activations = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: bullUiExtensions(
            colors: testBullTheme,
            brightness: Brightness.light,
          ),
        ),
        home: Scaffold(
          body: BullStatusBlock(
            icon: Icons.hourglass_empty,
            tone: BullStatusTone.warning,
            title: 'Waiting for Tor',
            description: 'Establishing the connection',
            progress: const LinearProgressIndicator(value: .42),
            action: BullButton.secondary(
              label: 'Retry',
              uppercase: true,
              onPressed: () => activations++,
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.text('Waiting for Tor')),
      matchesSemantics(label: 'Waiting for Tor', isHeader: true),
    );
    expect(find.text('Establishing the connection'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.hourglass_empty)).color,
      testBullTheme.warning,
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(find.bySemanticsLabel('Retry'));
    expect(activations, 1);
  });
}
