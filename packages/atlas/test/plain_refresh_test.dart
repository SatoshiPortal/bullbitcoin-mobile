import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'refresh_frame_checks.dart';

void main() {
  testWidgets('a pending transaction gives its app bar line to the pull', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: refreshFrameTheme(),
        localizationsDelegates: bullUiLocalizationsDelegates,
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: TransactionDetailsViewPage(
          title: const TransactionDetailsTitle.kind(.bitcoinPayment),
          fromHistory: false,
          busy: true,
          onRefresh: simulateAtlasRefresh,
          onClose: () {},
          rows: const [
            TransactionDetailsTextRow(
              label: TransactionDetailsLabel.kind(.status),
              value: 'Working',
            ),
          ],
        ),
      ),
    );
    await expectFrameRefresh(
      tester,
      first: find.text('Working'),
      stationary: find.byType(AppBar),
      settle: false,
    );
  });

  for (final (id, first, fixed) in [
    ('accounts-coins', find.text('Savings'), find.byType(BullTopBar).first),
    (
      'activity-transaction',
      find.byType(BullAmountHero).first,
      find.byType(AppBar),
    ),
    (
      'activity-pending',
      find.byType(BullAmountHero).first,
      find.byType(AppBar),
    ),
    (
      'settings-service-status',
      find.text('Internet connection'),
      find.text('STATUS'),
    ),
    ('settings-electrum', find.byType(BullTabs), find.text('ELECTRUM SERVER')),
    ('settings-mempool', find.byType(BullTabs), find.text('MEMPOOL SERVER')),
    (
      'settings-logs',
      find.byKey(const ValueKey('2026-12-09T09:42:14Z')),
      find.text('Logs'),
    ),
  ]) {
    testWidgets('$id pulls in a gap without moving its chrome', (tester) async {
      await mountRefreshFrame(tester, id);
      await expectFrameRefresh(tester, first: first, stationary: fixed);
    });
  }
}
