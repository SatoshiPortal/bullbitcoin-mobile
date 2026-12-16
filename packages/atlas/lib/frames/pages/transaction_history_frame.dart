import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show Icons, StatefulBuilder;

class TransactionHistoryFrame extends StatefulWidget {
  final AtlasEntry entry;

  const TransactionHistoryFrame({required this.entry, super.key});

  @override
  State<TransactionHistoryFrame> createState() =>
      _TransactionHistoryFrameState();
}

class _TransactionHistoryFrameState extends State<TransactionHistoryFrame> {
  static const _fixtures = [
    (id: 'sample-pending', sats: -24000, status: 'Pending', pending: true),
    (id: 'sample-receive', sats: 125000, status: '2 hours ago', pending: false),
    (id: 'sample-send', sats: -56000, status: '4 hours ago', pending: false),
  ];
  static const _filters = [
    'All',
    'Send',
    'Receive',
    'Swap',
    'Payjoin',
    'Sell',
    'Buy',
    'Withdraw',
    'Pay',
    'Funding',
    'Reward',
    'Refund',
  ];
  int _filter = 0;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final pendingDay = DateTime(now.year, now.month, now.day + 1);
        final byDay = <int, List<TransactionHistoryRowBuilder>>{};
        for (final fixture in _fixtures) {
          final outgoing = fixture.sats < 0;
          if (_filter != 0 && _filter != (outgoing ? 1 : 2)) continue;
          final day = fixture.pending ? pendingDay : today;
          (byDay[day.millisecondsSinceEpoch] ??= []).add(
            (context) => TransactionHistoryRowData(
              key: ValueKey(fixture.id),
              direction: outgoing
                  ? TransactionHistoryDirection.outgoing
                  : TransactionHistoryDirection.incoming,
              networkLabel: 'Bitcoin',
              networkColor: context.bull.onTertiary,
              signedSats: fixture.sats,
              status: TransactionHistoryStatusData(
                fixture.status,
                icon: fixture.pending ? null : Icons.check_circle,
                stateLabel: fixture.pending ? null : 'Confirmed',
              ),
              onTap: () => AtlasLink.open(
                context,
                'activity-transaction',
                pathParameters: {'txId': fixture.id},
              ),
            ),
          );
        }
        return TransactionHistoryPage(
          title: 'Transactions',
          exportLabel: 'Export CSV',
          loadingMessage: 'Loading transactions…',
          pendingLabel: 'Pending',
          todayLabel: 'Today',
          yesterdayLabel: 'Yesterday',
          emptyMessage: 'No transactions yet.',
          filters: [
            for (var i = 0; i < _filters.length; i++)
              TransactionHistoryFilterData(
                title: _filters[i],
                isSelected: _filter == i,
                onTap: () => setPageState(() => _filter = i),
              ),
          ],
          itemsByDay: byDay,
          onBack: () => context.go('/wallet'),
          onExport: () => AtlasLink.open(context, 'activity-export'),
          onRefresh: simulateAtlasRefresh,
        );
      },
    ),
  );
}
