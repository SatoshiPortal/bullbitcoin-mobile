import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show Icons, StatefulBuilder;

class ActivityExchangeFrame extends StatefulWidget {
  const ActivityExchangeFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<ActivityExchangeFrame> createState() => _ActivityExchangeFrameState();
}

class _ActivityExchangeFrameState extends State<ActivityExchangeFrame> {
  static const _filters = [
    'All',
    'Sell',
    'Buy',
    'Withdraw',
    'Pay',
    'Funding',
    'Reward',
    'Refund',
  ];
  static const _orders = [
    (id: 'atlas-buy', type: 'Buy', sats: 150000, status: '2 hours ago'),
    (id: 'atlas-sell', type: 'Sell', sats: 200000, status: '4 hours ago'),
  ];
  String _filter = 'All';

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) {
        final now = DateTime.now();
        final day = DateTime(
          now.year,
          now.month,
          now.day,
        ).millisecondsSinceEpoch;
        final rows = <TransactionHistoryRowBuilder>[
          for (final order in _orders)
            if (_filter == 'All' || _filter == order.type)
              (context) => TransactionHistoryRowData(
                key: ValueKey('exchange-${order.type}'),
                direction: .exchange,
                networkLabel: order.type,
                networkColor: context.bull.border,
                signedSats: order.sats,
                status: TransactionHistoryStatusData(
                  order.status,
                  icon: Icons.check_circle,
                  stateLabel: 'Completed',
                ),
                onTap: () => AtlasLink.open(
                  context,
                  'activity-order',
                  pathParameters: {'orderId': order.id},
                ),
              ),
        ];
        return TransactionHistoryPage(
          title: 'Transactions',
          exportLabel: 'Export CSV',
          loadingMessage: 'Loading transactions…',
          pendingLabel: 'Pending',
          todayLabel: 'Today',
          yesterdayLabel: 'Yesterday',
          emptyMessage: 'No transactions yet.',
          filters: [
            for (final filter in _filters)
              TransactionHistoryFilterData(
                title: filter,
                isSelected: _filter == filter,
                onTap: () => setPageState(() => _filter = filter),
              ),
          ],
          itemsByDay: {if (rows.isNotEmpty) day: rows},
          onBack: () => AtlasLink.back(context),
          onExport: () => AtlasLink.open(context, 'activity-export'),
          onRefresh: simulateAtlasRefresh,
        );
      },
    ),
  );
}
