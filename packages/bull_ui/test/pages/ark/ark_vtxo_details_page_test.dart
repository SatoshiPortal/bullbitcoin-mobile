import 'package:bull_ui/bull_ui.dart' show BullScaffold;
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('the VTXO detail exposes its resolved warning and renew action', (
    tester,
  ) async {
    var requests = 0;
    await mountArk(
      tester,
      BullScaffold(
        body: ArkVtxoDetailsPage(
          data: const ArkVtxoDetailsData(
            amount: '125,000 sats',
            headline: 'Expiring',
            warning: null,
            note: 'Renew to extend expiry',
            noteWarning: true,
            canRenew: true,
            tone: ArkVtxoDetailTone.expiring,
            rows: [
              ArkVtxoDetailRowData(label: 'State', displayValue: 'Expiring'),
            ],
          ),
          copy: const ArkVtxoDetailsCopy(
            vtxoDetails: 'VTXO details',
            vtxosRenew: 'Renew',
          ),
          onBack: () {},
          onRenew: () => requests++,
        ),
      ),
    );

    expect(find.text('125,000 sats'), findsOneWidget);
    expect(find.text('Renew to extend expiry'), findsOneWidget);
    final renew = find.bySemanticsLabel('Renew');
    expect(renew, findsOneWidget);
    await tester.tap(renew);
    expect(requests, 1);
  });
}
