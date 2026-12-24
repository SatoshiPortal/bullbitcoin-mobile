import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullScaffold;
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

ArkExitDetailsPage _page({bool hidden = false}) => ArkExitDetailsPage(
  sats: BigInt.from(25000),
  hidden: hidden,
  status: ArkExitDisplayStatus.pending,
  hasClaimableHeight: false,
  showSteps: true,
  stale: false,
  waitingSats: BigInt.from(150000),
  onBack: () {},
  onRefresh: null,
);

void main() {
  testWidgets('a pending exit says how much it waits for', (tester) async {
    await mountArk(tester, BullScaffold(body: _page()));
    expect(find.textContaining('Add at least 150,000 sats'), findsOneWidget);
  });

  testWidgets('hidden amounts also hide the amount needed for fees', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await mountArk(tester, BullScaffold(body: _page(hidden: true)));
    expect(find.textContaining('150,000'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('150,000')), findsNothing);
    expect(find.textContaining('Add at least ••••'), findsOneWidget);
    semantics.dispose();
  });
}
