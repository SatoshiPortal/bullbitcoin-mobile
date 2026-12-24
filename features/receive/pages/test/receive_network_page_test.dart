import 'package:receive_pages/receive_pages.dart'
    show ReceiveLocalizations, ReceiveNetworkMethod, ReceiveNetworkPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('receive network segments have full-size tap targets', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: const [
            ReceiveLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          home: Scaffold(
            body: Center(
              child: ReceiveNetworkPage(
                methods: const {
                  ReceiveNetworkMethod.bitcoin,
                  ReceiveNetworkMethod.lightning,
                },
                selected: ReceiveNetworkMethod.bitcoin,
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.bySemanticsLabel('Bitcoin'), findsOneWidget);
      expect(find.bySemanticsLabel('Lightning'), findsOneWidget);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    } finally {
      semantics.dispose();
    }
  });
}
