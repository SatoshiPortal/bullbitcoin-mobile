import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/wallet_demo_history.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

class TransactionHistoryFrame extends StatefulWidget {
  final AtlasEntry entry;

  const TransactionHistoryFrame({required this.entry, super.key});

  @override
  State<TransactionHistoryFrame> createState() =>
      _TransactionHistoryFrameState();
}

class _TransactionHistoryFrameState extends State<TransactionHistoryFrame> {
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
        final session = AtlasWalletScope.of(context);
        final byDay = groupDemoTransactions(
          session.transactions.where(
            (tx) => _filter == 0 || _filter == (tx.sats < 0 ? 1 : 2),
          ),
          session.clock,
        );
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
          itemsByDay: {
            for (final entry in byDay.entries)
              entry.key: [
                for (final tx in entry.value)
                  (context) => demoTransactionRow(context, tx, session.clock),
              ],
          },
          onBack: () => context.go('/wallet'),
          onExport: () => AtlasLink.open(context, 'activity-export'),
          onRefresh: simulateAtlasRefresh,
        );
      },
    ),
  );
}
