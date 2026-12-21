import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullFadingLinearProgress, BullUiLocalizations;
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
        localizationsDelegates: const [
          BullUiLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: SpWalletDetailPage(
          balance: const SizedBox(key: balance, height: 185),
          isLoading: true,
          status: const SpWalletHeroScanStatus(
            SpWalletScanStatusDisplay.behind,
          ),
          historyByDay: const {},
          onRefresh: simulateAtlasRefresh,
          onBack: () {},
          onSettings: () {},
          onCoins: () {},
          onScan: () {},
          onHeaderValidation: () {},
          onReceive: () {},
          onSend: () {},
        ),
      ),
    );
    // The loading indicator stays in place through a pull without adding
    // a refresh line of its own.
    expect(find.byType(BullFadingLinearProgress), findsOneWidget);
    await expectFrameRefresh(
      tester,
      first: find.text('Coins'),
      slow: find.byKey(balance),
      pageProgress: find.descendant(
        of: find.byType(BullFadingLinearProgress),
        matching: find.byType(LinearProgressIndicator),
      ),
      refreshLine: false,
      settle: false,
    );
    expect(find.byType(BullFadingLinearProgress), findsOneWidget);
  });
}
