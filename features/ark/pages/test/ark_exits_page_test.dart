import 'package:ark_pages/ark_pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('online empty exits still exposes the emergency exit action', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkExitsPage(
        data: const ArkExitsData(
          online: true,
          empty: true,
          available: true,
          hidden: false,
          stale: false,
          recovery: false,
          waitingSats: null,
          rows: [],
        ),
        detail: null,
        onBack: () {},
        onNewExit: () => actions++,
        onSendOnChain: () {},
        onRefresh: () async {},
        onDetails: (_) {},
      ),
    );
    expect(
      find.text(
        'You haven’t started an emergency exit. Exits you start will show up here.',
      ),
      findsOneWidget,
    );
    expect(find.text('Ark server is online'), findsOneWidget);
    expectOneRefreshAction(tester);
    expect(find.bySemanticsLabel('Start emergency exit'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Start emergency exit'));
    expect(actions, 1);
  });

  ArkExitsPage page({bool hidden = false, int sats = 25000, int? waiting}) =>
      ArkExitsPage(
        data: ArkExitsData(
          online: true,
          empty: false,
          available: true,
          hidden: hidden,
          stale: true,
          recovery: true,
          waitingSats: waiting == null ? null : BigInt.from(waiting),
          rows: [
            ArkExitRowData(
              id: 'atlas-exit',
              sats: BigInt.from(sats),
              status: ArkExitDisplayStatus.pending,
              vtxoCount: 1,
              tone: ArkExitTone.warning,
            ),
          ],
        ),
        detail: null,
        onBack: () {},
        onNewExit: () {},
        onSendOnChain: () {},
        onRefresh: () async {},
        onDetails: (_) {},
      );

  testWidgets('a row shows its amount, and the notes and waiting message', (
    tester,
  ) async {
    await mountArk(tester, page(waiting: 1500));
    expect(find.text('25,000 SATS', findRichText: true), findsOneWidget);
    expect(find.textContaining('Last observed data'), findsOneWidget);
    expect(find.textContaining('Recovery must finish'), findsOneWidget);
    expect(find.textContaining('Add at least 1,500 sats'), findsOneWidget);
  });

  testWidgets('hidden amounts show the placeholder in the row', (tester) async {
    await mountArk(tester, page(hidden: true));
    expect(find.text('••••'), findsOneWidget);
    expect(find.textContaining('25,000'), findsNothing);
  });

  testWidgets('hidden amounts also hide the amount needed for fees', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await mountArk(tester, page(hidden: true, waiting: 150000));
    expect(find.textContaining('150,000'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('150,000')), findsNothing);
    expect(find.textContaining('Add at least ••••'), findsOneWidget);
    semantics.dispose();
  });

  for (final locale in arkAmountLocales) {
    testWidgets('amounts keep ASCII digits in $locale', (tester) async {
      await mountArk(tester, page(sats: 1234567), locale: locale);
      expect(
        find.text(arkExpectedGrouping(locale, 1234567)),
        findsNothing,
        reason: 'the unit follows the amount',
      );
      expect(
        find.textContaining(arkExpectedGrouping(locale, 1234567)),
        findsOneWidget,
      );
    });
  }
}
