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
      pageProgress: find.descendant(
        of: find.byType(SpHeaderValidationCard),
        matching: find.byType(LinearProgressIndicator),
      ),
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
    // The loading bar is the only visible line; the wallet home adds no
    // refresh line of its own, so a pull leaves it in place.
    Iterable<Element> visibleLines() =>
        find.byType(LinearProgressIndicator).evaluate().where((element) {
          final fade = element.findAncestorWidgetOfExactType<FadeTransition>();
          return fade == null || fade.opacity.value > 0;
        });
    expect(visibleLines(), hasLength(1));
    await expectFrameRefresh(
      tester,
      first: find.text('Scan behind'),
      slow: find.byKey(balance),
      pageProgress: find.byType(LinearProgressIndicator),
      refreshLine: false,
      settle: false,
    );
    expect(visibleLines(), hasLength(1));
  });
}
