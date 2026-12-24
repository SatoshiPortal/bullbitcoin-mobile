import 'package:ark_pages/ark_pages.dart'
    show ArkAccountCopy, ArkAccountData, ArkAccountPage;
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
            balance: '125,000',
            unit: 'SATS',
            qualifier: 'Last observation',
            attention: enabled ? null : 'Ark payments are off',
          ),
          copy: const ArkAccountCopy(
            receive: 'Receive',
            send: 'Send',
            title: 'Ark',
            walletArkSettings: 'Ark settings',
            vtxos: 'VTXOs',
            unavailable: 'Unavailable',
            tryAgain: 'Try again',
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
      expect(find.text('Last observation'), findsOneWidget);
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
        await tester.tap(find.bySemanticsLabel('Ark payments are off'));
        expect(actions, ['vtxos']);
      }
      await tester.tap(find.byTooltip('Ark settings'));
      expect(settings, 1);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });
  }
}
