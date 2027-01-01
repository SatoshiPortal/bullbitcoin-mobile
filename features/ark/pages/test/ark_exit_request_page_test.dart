import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullCheckbox;
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets(
    'exit selection names its checkboxes and shows the current fee estimate',
    (tester) async {
      final toggled = <(String, bool)>[];
      await mountArk(
        tester,
        ArkExitRequestPage(
          data: ArkExitRequestData(
            claim: false,
            ready: true,
            selectedOnly: true,
            consumed: false,
            ids: ['atlas-vtxo'],
            valueSats: BigInt.from(200000),
            hidden: false,
            destination: '',
            maximum: '',
            eligible: [
              ArkExitChoiceData(
                id: 'atlas-vtxo',
                sats: BigInt.from(200000),
                blocksLeft: null,
                selected: true,
              ),
            ],
            fees: ArkExitEstimateData(
              loading: false,
              totalSats: BigInt.from(400),
              failure: null,
              breakdown: null,
            ),
          ),
          onBack: () {},
          onContinue: () {},
          onSelectMode: (_) {},
          onSelectAll: (_) {},
          onSelectVtxo: (id, selected) => toggled.add((id, selected)),
          onDestination: (_) {},
          onMaximum: (_) {},
        ),
      );
      expect(find.text('400 sats'), findsOneWidget);
      expect(find.bySemanticsLabel('atlas-vtxo'), findsWidgets);
      final checkbox = find.byType(BullCheckbox);
      expect(
        tester.getSemantics(checkbox),
        matchesSemantics(
          label: 'atlas-vtxo',
          hasCheckedState: true,
          isChecked: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
        ),
      );
      await tester.tap(checkbox);
      expect(toggled, [('atlas-vtxo', false)]);
    },
  );

  testWidgets('hidden amounts mask the value, the fees and the estimated net', (
    tester,
  ) async {
    await mountArk(
      tester,
      ArkExitRequestPage(
        data: ArkExitRequestData(
          claim: false,
          ready: true,
          selectedOnly: false,
          consumed: false,
          ids: const ['atlas-vtxo'],
          valueSats: BigInt.from(200000),
          hidden: true,
          destination: '',
          maximum: '',
          eligible: const [],
          fees: ArkExitEstimateData(
            loading: false,
            totalSats: BigInt.from(1200),
            failure: null,
            breakdown: (
              broadcast: BigInt.from(800),
              claim: BigInt.from(400),
              net: BigInt.from(198800),
              after: BigInt.from(198000),
            ),
          ),
        ),
        onBack: () {},
        onContinue: () {},
        onSelectMode: (_) {},
        onSelectAll: (_) {},
        onSelectVtxo: (_, _) {},
        onDestination: (_) {},
        onMaximum: (_) {},
      ),
    );
    expect(find.textContaining('200,000'), findsNothing);
    expect(find.textContaining('1,200'), findsNothing);
    expect(find.textContaining('800'), findsNothing);
    expect(find.textContaining('400'), findsNothing);
    expect(find.textContaining('198,800'), findsNothing);
    // The value, the total, the broadcast fee, the claim fee, the net and what is left after all fees.
    expect(find.text('••••'), findsNWidgets(6));
  });
}
