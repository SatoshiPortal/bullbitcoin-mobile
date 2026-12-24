import 'package:ark_pages/ark_pages.dart'
    show ArkUnavailableData, ArkUnavailablePage;
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('unavailable announces the reason and a named back action', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkUnavailablePage(
        data: const ArkUnavailableData(title: 'Ark', message: 'No Ark runtime'),
        onBack: () => actions++,
      ),
    );
    expect(find.text('No Ark runtime'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    expect(actions, 1);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });
}
