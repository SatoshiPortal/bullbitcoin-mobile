import 'package:ark_pages/ark_pages.dart'
    show
        ArkExitChoiceData,
        ArkExitEstimateData,
        ArkExitRequestCopy,
        ArkExitRequestData,
        ArkExitRequestPage;
import 'package:flutter_test/flutter_test.dart';
import 'package:bull_ui/bull_ui.dart' show BullCheckbox;

import 'ark_test_app.dart';

void main() {
  testWidgets(
    'exit selection names its checkboxes and shows the current fee estimate',
    (tester) async {
      final toggled = <(String, bool)>[];
      await mountArk(
        tester,
        ArkExitRequestPage(
          data: const ArkExitRequestData(
            claim: false,
            ready: true,
            selectedOnly: true,
            consumed: false,
            ids: ['atlas-vtxo'],
            value: '200,000 sats',
            destination: '',
            maximum: '',
            eligible: [
              ArkExitChoiceData(
                id: 'atlas-vtxo',
                amount: '200,000 sats',
                expiry: null,
                selected: true,
              ),
            ],
            fees: ArkExitEstimateData(
              loading: false,
              total: '400 sats',
              failure: null,
              breakdown: null,
            ),
          ),
          copy: const ArkExitRequestCopy(
            exitChooseAtLeastOne: 'Select at least one',
            exitAllEligible: 'All eligible',
            exitSelected: 'Selected',
            exitSendFundsTo: 'Send funds to',
            exitBitcoinAddress: 'Bitcoin address',
            claimDestination: 'Claim destination',
            exitFeesTitle: 'Fees',
            exitFeesAfterReview: 'Fees after review',
            exitMaximumClaimFee: 'Maximum claim fee',
            exitChooseVtxos: 'Choose VTXOs',
            exitClearAll: 'Clear all',
            exitSelectAll: 'Select all',
            exitEstimatedTotalFees: 'Estimated total fees',
            exitBroadcastFees: 'Broadcast fees',
            exitBroadcastFeesNote: 'Broadcast note',
            exitClaimFee: 'Claim fee',
            exitClaimFeeNote: 'Claim note',
            exitEstimatedToReceive: 'Estimated to receive',
            exitFeesEstimateNote: 'Estimate only',
            confirm: 'Review exit',
            title: 'New exit',
            intro: 'Choose what to exit',
            count: 'Count',
            value: 'Value',
            loadingLabel: 'Loading Ark…',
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
}
