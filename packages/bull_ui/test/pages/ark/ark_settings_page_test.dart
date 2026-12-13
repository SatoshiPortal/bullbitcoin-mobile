import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('enabled Ark settings exposes the wallet destination', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkSettingsPage(
        data: const ArkSettingsData(enabled: true, busy: false, failure: null),
        copy: const ArkSettingsCopy(
          title: 'Ark',
          settingsOffTitle: 'Ark is off',
          settingsOffBody: 'Enable Ark',
          settingsWalletRow: 'Ark wallet',
          arkInfo: 'Ark info',
          vtxos: 'VTXOs',
          boardToArk: 'Board to Ark',
          exits: 'Exits',
          backgroundNotice: 'Background notice',
          unavailable: 'Unavailable',
          retry: 'Retry',
        ),
        nextRound: const ArkNextRoundCard(
          label: 'Next round',
          value: 'in 3 min.',
        ),
        onBack: () {},
        onRetry: () {},
        onToggle: (_) {},
        onAccount: () => actions++,
        onInfo: () {},
        onVtxos: () {},
        onBoard: () {},
        onExits: () {},
      ),
    );
    expect(find.text('in 3 min.'), findsOneWidget);
    expect(find.bySemanticsLabel('Ark wallet'), findsOneWidget);
    await tester.tap(find.text('Ark wallet'));
    expect(actions, 1);
  });

  testWidgets(
    'null onBoard and onExits hide Board and Exits rows while info and VTXOs stay',
    (tester) async {
      await mountArk(
        tester,
        ArkSettingsPage(
          data: const ArkSettingsData(
            enabled: true,
            busy: false,
            failure: null,
          ),
          copy: const ArkSettingsCopy(
            title: 'Ark',
            settingsOffTitle: 'Ark is off',
            settingsOffBody: 'Enable Ark',
            settingsWalletRow: 'Ark wallet',
            arkInfo: 'Ark info',
            vtxos: 'VTXOs',
            boardToArk: 'Board to Ark',
            exits: 'Exits',
            backgroundNotice: 'Background notice',
            unavailable: 'Unavailable',
            retry: 'Retry',
          ),
          nextRound: null,
          onBack: () {},
          onRetry: () {},
          onToggle: (_) {},
          onAccount: () {},
          onInfo: () {},
          onVtxos: () {},
          onBoard: null,
          onExits: null,
        ),
      );
      expect(find.text('Board to Ark'), findsNothing);
      expect(find.text('Exits'), findsNothing);
      expect(find.text('Ark wallet'), findsOneWidget);
      expect(find.text('Ark info'), findsOneWidget);
      expect(find.text('VTXOs'), findsOneWidget);
    },
  );
}
