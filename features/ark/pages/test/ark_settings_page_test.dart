import 'package:ark_pages/ark_pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('enabled Ark settings exposes the wallet destination', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkSettingsPage(
        data: const ArkSettingsData(enabled: true, busy: false, failure: null),
        nextRound: const ArkNextRoundCard(status: ArkNextRoundInMinutes(3)),
        onBack: () {},
        onRetry: () {},
        onToggle: (_) {},
        onAccount: () => actions++,
        onInfo: () {},
        onVtxos: () {},
        onBoard: () {},
        onExits: () {},
      ),
    );
    expect(find.text('in 3 min.'), findsOneWidget);
    expect(find.bySemanticsLabel('Ark wallet'), findsOneWidget);
    await tester.tap(find.text('Ark wallet'));
    expect(actions, 1);
  });
}
