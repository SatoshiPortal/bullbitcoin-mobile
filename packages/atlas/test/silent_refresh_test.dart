import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'refresh_frame_checks.dart';

void main() {
  testWidgets('Silent wallet balance moves at quarter speed', (tester) async {
    await mountRefreshFrame(tester, 'tools-sp-wallet-detail');
    await expectFrameRefresh(
      tester,
      first: find.text('Scan behind'),
      slow: find.byType(WalletDetailBalanceCard),
    );
  });

  testWidgets('Silent loading yields its line to pull feedback', (
    tester,
  ) async {
    const balance = ValueKey('balance');
    await tester.pumpWidget(
      MaterialApp(
        theme: refreshFrameTheme(),
        home: SpWalletDetailPage(
          copy: const (
            title: 'Silent wallet',
            settings: 'Settings',
            receive: 'Receive',
            send: 'Send',
            empty: 'Empty',
            loading: 'Loading',
            pending: 'Pending',
            today: 'Today',
            yesterday: 'Yesterday',
          ),
          settingsIcon: const Icon(Icons.settings),
          balance: const SizedBox(key: balance, height: 185),
          isLoading: true,
          scanStatus: 'Scan behind',
          historyByDay: const {},
          onRefresh: simulateAtlasRefresh,
          onBack: () {},
          onSettings: () {},
          onScan: () {},
          onReceive: () {},
          onSend: () {},
        ),
      ),
    );
    final lines = find.byType(LinearProgressIndicator);
    // The overlay also installs a hidden line; only the loading bar is visible.
    expect(
      tester
          .widgetList<LinearProgressIndicator>(lines)
          .where((line) => line.value == null),
      hasLength(1),
    );
    await expectFrameRefresh(
      tester,
      first: find.text('Scan behind'),
      slow: find.byKey(balance),
      settle: false,
    );
    expect(
      tester
          .widgetList<LinearProgressIndicator>(lines)
          .where((line) => line.value == null),
      hasLength(1),
    );
  });
}
