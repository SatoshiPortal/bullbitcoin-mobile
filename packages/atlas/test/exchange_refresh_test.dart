import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'refresh_frame_checks.dart';

void main() {
  testWidgets('the visible chart slot moves with the slow plane', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: refreshFrameTheme(),
        home: Scaffold(
          body: ExchangeDashboardPage(
            depositButton: 'Deposit',
            withdrawButton: 'Withdraw',
            settingsScreenTitle: 'Settings',
            top: const ExchangeDashboardTop(
              balances: [],
              actions: SizedBox.shrink(),
              chart: Center(child: Text('Chart')),
              showChart: true,
            ),
            brand: const SizedBox.shrink(),
            settingsIcon: const Icon(Icons.settings),
            announcements: const SizedBox.shrink(),
            cards: const [Text('First card')],
            onRefresh: simulateAtlasRefresh,
            chartVisible: (_) => true,
            onHideChart: (_) {},
            onDeposit: () {},
            onWithdraw: () {},
            onExit: () {},
            onOpenSettings: () {},
          ),
        ),
      ),
    );
    final chart = find.text('Chart');
    await expectFrameRefresh(
      tester,
      first: find.text('First card'),
      slow: chart,
      start: chart,
    );
  });

  testWidgets('Exchange keeps the band behind its moving content', (
    tester,
  ) async {
    await mountRefreshFrame(tester, 'exchange-dashboard');
    await expectFrameRefresh(
      tester,
      first: find.text('Activate Recurring Buy'),
      slow: find.byType(ExchangeDashboardTop),
      stationary: find
          .descendant(
            of: find.byType(ExchangeDashboardTop),
            matching: find.byType(ColoredBox),
          )
          .first,
      start: find.text('250.00 CAD'),
    );
  });
}
