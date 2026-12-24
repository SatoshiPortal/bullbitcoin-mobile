import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/wallet_demo_history.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionHistoryDirection,
        TransactionHistoryEmptyData,
        TransactionHistoryFilterSheet,
        TransactionHistoryPage,
        TransactionHistoryRow;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart'
    show
        BuildContext,
        State,
        StatefulBuilder,
        StatefulWidget,
        TimeOfDay,
        Widget,
        WidgetsBinding;

const atlasActivityFilterCopy = (
  title: 'Filters',
  walletActivity: 'Wallet activity',
  exchangeOrders: 'Exchange orders',
  reset: 'Reset',
);

TransactionHistoryEmptyData atlasEmptyActivity(BuildContext context) => (
  title: 'No activity yet',
  description:
      'Payments you send and receive, and your exchange orders, show here.',
  receiveLabel: 'Receive',
  buyLabel: 'Buy Bitcoin',
  onReceive: () => AtlasLink.open(context, 'receive-bitcoin'),
  onBuy: () => AtlasLink.open(context, 'exchange-buy'),
);

class TransactionHistoryFrame extends StatefulWidget {
  final AtlasEntry entry;
  final Future<void> Function(BuildContext)? openExportOnMount;

  const TransactionHistoryFrame({
    required this.entry,
    super.key,
    this.openExportOnMount,
  });

  @override
  State<TransactionHistoryFrame> createState() =>
      _TransactionHistoryFrameState();
}

class _TransactionHistoryFrameState extends State<TransactionHistoryFrame> {
  static const _filterLabels = [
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
  Set<int> _filters = const {};
  bool _openedExport = false;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) {
        final openExport = widget.openExportOnMount;
        if (openExport != null && !_openedExport) {
          _openedExport = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) openExport(context);
          });
        }
        final session = AtlasWalletScope.of(context);
        final loading =
            AtlasFixtureVariants.of(context, widget.entry.id) == 'loading';
        final byDay = groupDemoTransactions(
          session.transactions.where(
            (tx) => _filters.isEmpty || _filters.contains(tx.sats < 0 ? 1 : 2),
          ),
          session.clock,
        );
        return TransactionHistoryPage(
          title: 'Activity',
          filterLabel: 'Filters',
          loadingMessage: 'Loading transactions…',
          pendingLabel: 'Pending',
          todayLabel: 'Today',
          yesterdayLabel: 'Yesterday',
          emptyMessage: 'No transactions match this filter.',
          empty: atlasEmptyActivity(context),
          hasActivity: !loading && session.transactions.isNotEmpty,
          isFilterActive: !loading && _filters.isNotEmpty,
          itemsByDay: loading
              ? null
              : {
                  for (final entry in byDay.entries)
                    entry.key: [
                      for (final (index, tx) in entry.value.indexed)
                        (context) {
                          final row = demoTransactionRow(
                            context,
                            tx,
                            session.clock,
                          );
                          final timestamp = tx.confirmedAt;
                          final detail = timestamp == null
                              ? 'Pending'
                              : TimeOfDay.fromDateTime(timestamp)
                                    .format(context);
                          return TransactionHistoryRow(
                            row,
                            key: row.key,
                            title:
                                row.direction ==
                                    TransactionHistoryDirection.incoming
                                ? 'Received'
                                : 'Sent',
                            subtitle: '${row.networkLabel} · $detail',
                            showDivider: index < entry.value.length - 1,
                          );
                        },
                    ],
                },
          onBack: openExport == null
              ? () => context.go('/wallet')
              : () =>
                    AtlasLink.back(context, fallbackEntryId: 'backup-settings'),
          onFilter: () => TransactionHistoryFilterSheet.show<int>(
            context: context,
            selected: _filters,
            all: 0,
            walletTypes: {for (var i = 0; i < 5; i++) i: _filterLabels[i]},
            orderTypes: {
              for (var i = 5; i < _filterLabels.length; i++)
                i: _filterLabels[i],
            },
            copy: atlasActivityFilterCopy,
            onChanged: (selected) {
              if (context.mounted) {
                setPageState(() => _filters = selected);
              }
            },
          ),
          onRefresh: simulateAtlasRefresh,
        );
      },
    ),
  );
}
