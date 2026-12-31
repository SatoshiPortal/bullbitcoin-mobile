import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountText, BullCheckbox, BullSpacing;
import 'package:flutter/widgets.dart'
    show MediaQuery, MediaQueryData, Size, TextScaler;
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
      final amounts = tester
          .widgetList<BullAmountText>(find.byType(BullAmountText))
          .toList();
      expect(amounts.map((a) => (a.amount, a.unit)).toList(), [
        ('200,000', 'sats'),
        ('200,000', 'sats'),
        ('400', 'sats'),
      ]);
      expect(find.bySemanticsLabel('400 sats'), findsOneWidget);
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
    // The value, the total, the broadcast fee, the claim fee and the net.
    expect(find.text('••••'), findsNWidgets(5));
  });

  testWidgets('primary action stays pinned at viewport bottom with long list', (
    tester,
  ) async {
    final eligible = [
      for (var i = 0; i < 20; i++)
        ArkExitChoiceData(
          id: 'vtxo-$i',
          sats: BigInt.from(10000 + i),
          blocksLeft: 100 + i,
          selected: i == 0,
        ),
    ];
    await mountArk(
      tester,
      ArkExitRequestPage(
        data: ArkExitRequestData(
          claim: false,
          ready: true,
          selectedOnly: true,
          consumed: false,
          ids: const ['vtxo-0'],
          valueSats: BigInt.from(10000),
          hidden: false,
          destination: '',
          maximum: '',
          eligible: eligible,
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
        onSelectVtxo: (_, _) {},
        onDestination: (_) {},
        onMaximum: (_) {},
      ),
    );
    final action = find.bySemanticsLabel('Review exit');
    expect(action, findsOneWidget);
    final viewportHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(
      tester.getRect(action).bottom,
      moreOrLessEquals(viewportHeight - BullSpacing.md, epsilon: 1),
    );
  });

  testWidgets('exit request does not overflow at 320dp x 1.3 with max supply', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await mountArk(
      tester,
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: ArkExitRequestPage(
          data: ArkExitRequestData(
            claim: false,
            ready: true,
            selectedOnly: true,
            consumed: false,
            ids: const ['atlas-vtxo'],
            valueSats: BigInt.from(2100000000000000),
            hidden: false,
            destination: '',
            maximum: '',
            eligible: [
              ArkExitChoiceData(
                id: 'atlas-vtxo',
                sats: BigInt.from(2100000000000000),
                blocksLeft: 120,
                selected: true,
              ),
            ],
            fees: ArkExitEstimateData(
              loading: false,
              totalSats: BigInt.from(1200000),
              failure: null,
              breakdown: (
                broadcast: BigInt.from(800000),
                claim: BigInt.from(400000),
                net: BigInt.from(2099999998800000),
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
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(BullAmountText), findsNWidgets(6));
  });
}
