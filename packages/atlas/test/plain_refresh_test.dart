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
        home: PendingTransactionPage(
          data: const PendingTransactionData(title: 'Pending', working: true),
          onRefresh: simulateAtlasRefresh,
          onClose: () {},
          status: const Text('Working'),
          amount: const Text('100 sats'),
          details: const Text('Details'),
        ),
      ),
    );
    await expectFrameRefresh(
      tester,
      first: find.byType(BullTransactionDirectionBadge),
      stationary: find.byType(AppBar),
      settle: false,
    );
  });

  for (final (id, first, fixed) in [
    ('accounts-coins', find.text('Savings'), find.byType(BullTopBar).first),
    (
      'activity-transaction',
      find.byType(BullTransactionDirectionBadge).first,
      find.byType(AppBar),
    ),
    (
      'activity-pending',
      find.byType(BullTransactionDirectionBadge).first,
      find.byType(AppBar),
    ),
    (
      'settings-service-status',
      find.text('Internet connection'),
      find.text('Service Status'),
    ),
    (
      'settings-electrum',
      find.byType(BullSegmented),
      find.text('Electrum Server'),
    ),
    (
      'settings-mempool',
      find.byType(BullSegmented),
      find.text('Mempool Server'),
    ),
    (
      'settings-logs',
      find.byKey(const ValueKey('09:42:14')),
      find.text('Logs'),
    ),
  ]) {
    testWidgets('$id pulls in a gap without moving its chrome', (tester) async {
      await mountRefreshFrame(tester, id);
      await expectFrameRefresh(tester, first: first, stationary: fixed);
    });
  }
}
