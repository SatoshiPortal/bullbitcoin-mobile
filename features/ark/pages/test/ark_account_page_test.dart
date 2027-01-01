import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullIcons, BullNotice, Row;
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  for (final enabled in [true, false]) {
    testWidgets('account actions and accessibility (enabled: $enabled)', (
      tester,
    ) async {
      final actions = <String>[];
      var settings = 0;
      await mountArk(
        tester,
        ArkAccountPage(
          data: ArkAccountData(
            enabled: enabled,
            hasSnapshot: true,
            loading: false,
            sats: BigInt.from(125000),
            hidden: false,
            qualifier: ArkAccountQualifier.stale,
            attention: enabled ? null : ArkAccountAttention.offFunded,
          ),
          activity: null,
          fiat: null,
          onBack: () {},
          onSend: () => actions.add('send'),
          onReceive: () => actions.add('receive'),
          onVtxos: () => actions.add('vtxos'),
          onSettings: () => settings++,
          onRefresh: () async {},
          onRetry: () {},
        ),
      );
      expect(find.text('125,000'), findsOneWidget);
      expect(find.text('SATS'), findsOneWidget);
      expectOneRefreshAction(tester);
      expect(
        find.text('Last observed data. Refresh before reviewing a payment.'),
        findsOneWidget,
      );
      for (final label in ['Send', 'Receive']) {
        final action = find.bySemanticsLabel(label);
        expect(action, findsOneWidget);
        expect(
          tester.getSemantics(action),
          matchesSemantics(
            label: label,
            isButton: true,
            hasEnabledState: true,
            isEnabled: enabled,
            hasTapAction: enabled,
            hasFocusAction: enabled,
            isFocusable: enabled,
          ),
        );
        await tester.tap(action);
      }
      expect(actions, enabled ? ['send', 'receive'] : isEmpty);
      if (!enabled) {
        const copy =
            'Ark is off for new payments. Existing funds still need renewal and recovery remains available.';
        final notice = find.byType(BullNotice);
        expect(find.byIcon(BullIcons.infoOutline), findsNothing);
        final row = find
            .descendant(of: notice, matching: find.byType(Row))
            .first;
        expect(
          tester.getTopLeft(find.text(copy)).dx,
          tester.getTopLeft(row).dx,
        );
        await tester.tap(find.bySemanticsLabel(copy));
        expect(actions, ['vtxos']);
      }
      await tester.tap(find.byTooltip('Ark settings'));
      expect(settings, 1);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });
  }
}
