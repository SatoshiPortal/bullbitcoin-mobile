import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionDetailsLabel,
        TransactionDetailsTextRow,
        TransactionDetailsTitle,
        TransactionDetailsViewPage,
        TransactionsLocalizations;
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
        localizationsDelegates: const [
          TransactionsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        home: TransactionDetailsViewPage(
          title: const TransactionDetailsTitle.text('Pending'),
          fromHistory: false,
          busy: true,
          onRefresh: simulateAtlasRefresh,
          onClose: () {},
          rows: const [
            TransactionDetailsTextRow(
              label: TransactionDetailsLabel.text('Status'),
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
