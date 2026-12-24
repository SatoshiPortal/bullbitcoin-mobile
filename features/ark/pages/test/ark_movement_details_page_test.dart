import 'package:ark_pages/ark_pages.dart'
    show
        ArkMovementDetailRowData,
        ArkMovementDetailsCopy,
        ArkMovementDetailsData,
        ArkMovementDetailsPage;
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('movement details displays a resolved status and names Back', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkMovementDetailsPage(
        data: const ArkMovementDetailsData(
          incoming: true,
          failed: false,
          kind: 'Board',
          amount: '125,000',
          unit: 'sats',
          rows: [
            ArkMovementDetailRowData(
              label: 'Status',
              displayValue: 'Completed',
            ),
          ],
        ),
        copy: const ArkMovementDetailsCopy(
          movementDetailsTitle: 'Movement details',
          copied: 'Copied',
        ),
        onClose: () => actions++,
      ),
    );
    expect(find.text('+125,000'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    expect(actions, 1);
  });
}
