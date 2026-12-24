import 'package:ark_pages/ark_pages.dart'
    show ArkClaimRecoveryData, ArkClaimRecoveryPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('a signed recovery displays its facts and reports confirmation', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkClaimRecoveryPage(
        data: const ArkClaimRecoveryData(
          rows: [
            BullDetailsTableItem(
              label: 'Claim txid',
              displayValue: 'atlas-claim',
            ),
          ],
          loading: false,
          hidden: false,
          failure: null,
          outcome: null,
        ),
        onBack: () {},
        onRefresh: () {},
        onConfirm: () => actions++,
      ),
    );
    expect(find.text('atlas-claim'), findsOneWidget);
    expect(find.bySemanticsLabel('Resubmit this signed claim'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Resubmit this signed claim'));
    expect(actions, 1);
  });

  for (final (description, confirm, refresh) in [
    ('with confirm and refresh', true, true),
    ('with refresh only', false, true),
    ('without confirm or refresh', false, false),
  ]) {
    testWidgets('the loading footer stays labelled $description', (
      tester,
    ) async {
      await mountArk(
        tester,
        ArkClaimRecoveryPage(
          data: ArkClaimRecoveryData(
            rows: const [
              BullDetailsTableItem(label: 'Claim txid', displayValue: 'claim'),
            ],
            loading: true,
            hidden: false,
            failure: null,
            outcome: refresh ? 'Completed' : null,
          ),
          onBack: () {},
          onRefresh: () {},
          onConfirm: confirm ? () {} : null,
        ),
      );

      expect(find.byType(BullFadingLinearProgress), findsOneWidget);
      final loader = tester
          .widgetList<Semantics>(find.byType(Semantics))
          .singleWhere((node) => node.properties.label == 'Loading Ark…');
      expect(loader.properties.liveRegion, isTrue);
      expect(
        find.bySemanticsLabel('Resubmit this signed claim'),
        confirm ? findsOneWidget : findsNothing,
      );
      expect(
        find.bySemanticsLabel('Refresh'),
        refresh ? findsOneWidget : findsNothing,
      );
    });
  }
}
