import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/transaction_history_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart'
    show StatefulBuilder, TimeOfDay, WidgetBuilder;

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
    (id: 'atlas-buy', type: 'Buy', sats: 150000, hour: 15),
    (id: 'atlas-sell', type: 'Sell', sats: 200000, hour: 13),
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
        final visible = _orders
            .where((order) => _filter == 'All' || _filter == order.type)
            .toList();
        final rows = <WidgetBuilder>[
          for (final (index, order) in visible.indexed)
            (context) => TransactionHistoryRow(
              TransactionHistoryRowData(
                key: ValueKey('exchange-${order.type}'),
                direction: .exchange,
                networkLabel: order.type,
                networkColor: context.bull.border,
                signedSats: order.sats,
                status: const TransactionHistoryStatusData(
                  'Completed',
                  stateLabel: 'Completed',
                ),
                onTap: () => AtlasLink.open(
                  context,
                  'activity-order',
                  pathParameters: {'orderId': order.id},
                ),
              ),
              key: ValueKey('exchange-${order.type}'),
              flatTitle: order.type == 'Buy' ? 'Buy Bitcoin' : 'Sell Bitcoin',
              flatSubtitle:
                  'Exchange · ${TimeOfDay(hour: order.hour, minute: 0).format(context)}',
              flatAmountDirection: order.type == 'Buy' ? .incoming : .outgoing,
              showDivider: index < visible.length - 1,
            ),
        ];
        return TransactionHistoryPage(
          title: 'Activity',
          filterLabel: 'Filters',
          loadingMessage: 'Loading transactions…',
          pendingLabel: 'Pending',
          todayLabel: 'Today',
          yesterdayLabel: 'Yesterday',
          emptyMessage: 'No transactions match this filter.',
          empty: atlasEmptyActivity(context),
          hasActivity: _orders.isNotEmpty,
          isFilterActive: _filter != 'All',
          itemsByDay: {if (rows.isNotEmpty) day: rows},
          onBack: () => AtlasLink.back(context),
          onFilter: () async {
            final selected = await BullBottomSheet.show<String>(
              context: context,
              child: TransactionHistoryFilterSheet(
                selection: _filter,
                all: 'All',
                walletTypes: const <String, String>{},
                orderTypes: {for (final filter in _filters) filter: filter},
                copy: atlasActivityFilterCopy,
              ),
            );
            if (selected != null && context.mounted) {
              setPageState(() => _filter = selected);
            }
          },
          onRefresh: simulateAtlasRefresh,
        );
      },
    ),
  );
}
