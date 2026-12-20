import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart' show BullLoader, BullStatusTone;
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'refresh_frame_checks.dart';

void main() {
  testWidgets('Silent wallet balance moves at quarter speed', (tester) async {
    await mountRefreshFrame(tester, 'tools-sp-wallet-detail');
    await expectFrameRefresh(
      tester,
      first: find.text('Coins'),
      slow: find.byType(WalletDetailBalanceCard),
      refreshLine: false,
    );
  });

  testWidgets('Silent loading keeps its own line through a pull', (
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
            coins: 'Coins',
            receive: 'Receive',
            send: 'Send',
            empty: 'Empty',
            loading: 'Loading',
            pending: 'Pending',
            today: 'Today',
            yesterday: 'Yesterday',
          ),
          balance: const SizedBox(key: balance, height: 185),
          isLoading: true,
          status: (
            label: 'Scan behind',
            tone: BullStatusTone.warning,
            onTap: null,
          ),
          historyByDay: const {},
          onRefresh: simulateAtlasRefresh,
          onBack: () {},
          onSettings: () {},
          onCoins: () {},
          onScan: () {},
          onReceive: () {},
          onSend: () {},
        ),
      ),
    );
    // The loading indicator stays in place through a pull without adding
    // a refresh line of its own.
    expect(find.byType(BullLoader), findsOneWidget);
    await expectFrameRefresh(
      tester,
      first: find.text('Coins'),
      slow: find.byKey(balance),
      pageProgress: find.byType(BullLoader),
      refreshLine: false,
      settle: false,
    );
    expect(find.byType(BullLoader), findsOneWidget);
  });
}
