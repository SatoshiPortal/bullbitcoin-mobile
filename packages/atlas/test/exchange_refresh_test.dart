import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullPatternBackground, bullUiLocalizationsDelegates;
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
        localizationsDelegates: bullUiLocalizationsDelegates,
        home: Scaffold(
          body: ExchangeDashboardPage(
            depositButton: 'Deposit',
            withdrawButton: 'Withdraw',
            top: const ExchangeDashboardTop(
              label: 'Exchange balance',
              amount: 0,
              currencyCode: 'CAD',
              actions: SizedBox.shrink(),
              chart: Center(child: Text('Chart')),
              showChart: true,
            ),
            announcements: const SizedBox.shrink(),
            rows: const [Text('First card')],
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
      first: find.text('Recurring buy'),
      slow: find.byType(ExchangeDashboardTop),
      stationary: find
          .descendant(
            of: find.byType(ExchangeDashboardTop),
            matching: find.byType(BullPatternBackground),
          )
          .first,
      start: find.text('120,504.84'),
    );
  });
}
