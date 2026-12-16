import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show Icons;

class TransactionHistoryFrame extends StatelessWidget {
  final AtlasEntry entry;

  const TransactionHistoryFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _TransactionHistoryFixture(),
  );
}

class _TransactionHistoryFixture extends StatefulWidget {
  const _TransactionHistoryFixture();

  @override
  State<_TransactionHistoryFixture> createState() =>
      _TransactionHistoryFixtureState();
}

class _TransactionHistoryFixtureState
    extends State<_TransactionHistoryFixture> {
  static const _fixtures = [
    (id: 'sample-pending', sats: -24000, status: 'Pending', pending: true),
    (id: 'sample-receive', sats: 125000, status: '2 hours ago', pending: false),
    (id: 'sample-send', sats: -56000, status: '4 hours ago', pending: false),
  ];
  static const _filters = ['All', 'Send', 'Receive'];
  int _filter = 0;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final pending = DateTime(now.year, now.month, now.day + 1);
    final byDay = <int, List<TransactionHistoryRowBuilder>>{};
    for (final fixture in _fixtures) {
      final outgoing = fixture.sats < 0;
      if (_filter == 1 && !outgoing || _filter == 2 && outgoing) continue;
      final day = fixture.pending ? pending : today;
      (byDay[day.millisecondsSinceEpoch] ??= []).add(
        (context) => TransactionHistoryRowData(
          key: ValueKey(fixture.id),
          direction: outgoing
              ? TransactionHistoryDirection.outgoing
              : TransactionHistoryDirection.incoming,
          networkLabel: 'Bitcoin',
          networkColor: context.bull.onTertiary,
          amount: BullAmount.signedSats(
            fixture.sats,
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
          ),
          status: TransactionHistoryStatusData(
            fixture.status,
            icon: fixture.pending ? null : Icons.check_circle,
            stateLabel: fixture.pending ? null : 'Confirmed',
          ),
          onTap: () => context.go('/transaction/${fixture.id}'),
        ),
      );
    }
    return BullAmountScope(
      snapshot: const BullAmountSnapshot(
        unit: .sats,
        hideAmounts: false,
        isReady: true,
      ),
      writeUnit: (_) async => false,
      child: TransactionHistoryPage(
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
              onTap: () => setState(() => _filter = i),
            ),
        ],
        itemsByDay: byDay,
        onBack: () => context.go('/wallet'),
        onExport: () => context.go('/transactions/export'),
        onRefresh: simulateAtlasRefresh,
      ),
    );
  }
}
