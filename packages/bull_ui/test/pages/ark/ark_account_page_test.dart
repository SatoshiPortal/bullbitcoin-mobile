import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets(
    'account renders observed balance and forwards Send and Settings',
    (tester) async {
      var actions = 0;
      var settings = 0;
      await mountArk(
        tester,
        ArkAccountPage(
          data: const ArkAccountData(
            enabled: true,
            hasSnapshot: true,
            loading: false,
            balance: '125,000 sats',
            qualifier: 'Last observation',
            attention: null,
          ),
          copy: const ArkAccountCopy(
            receive: 'Receive',
            send: 'Send',
            title: 'Ark',
            walletArkSettings: 'Ark settings',
            refresh: 'Refresh',
            unavailable: 'Unavailable',
            tryAgain: 'Try again',
          ),
          activity: null,
          fiat: null,
          walletBackground: null,
          onBack: () {},
          onSend: () => actions++,
          onReceive: () {},
          onVtxos: () {},
          onSettings: () => settings++,
          onRefresh: () async {},
          onRetry: () {},
        ),
      );
      expect(find.text('125,000 sats'), findsOneWidget);
      expect(find.text('Last observation'), findsOneWidget);
      expect(find.bySemanticsLabel('Send'), findsOneWidget);
      await tester.tap(find.text('Send'));
      expect(actions, 1);
      await tester.tap(find.byTooltip('Ark settings'));
      expect(settings, 1);
    },
  );

  testWidgets('null onSend hides Send while Receive stays shown', (
    tester,
  ) async {
    var receives = 0;
    await mountArk(
      tester,
      ArkAccountPage(
        data: const ArkAccountData(
          enabled: true,
          hasSnapshot: true,
          loading: false,
          balance: '125,000 sats',
          qualifier: null,
          attention: null,
        ),
        copy: const ArkAccountCopy(
          receive: 'Receive',
          send: 'Send',
          title: 'Ark',
          walletArkSettings: 'Ark settings',
          refresh: 'Refresh',
          unavailable: 'Unavailable',
          tryAgain: 'Try again',
        ),
        activity: null,
        fiat: null,
        walletBackground: null,
        onBack: () {},
        onSend: null,
        onReceive: () => receives++,
        onVtxos: () {},
        onSettings: () {},
        onRefresh: () async {},
        onRetry: () {},
      ),
    );
    expect(find.text('Send'), findsNothing);
    expect(find.text('Receive'), findsOneWidget);
    await tester.tap(find.text('Receive'));
    expect(receives, 1);
  });
}
