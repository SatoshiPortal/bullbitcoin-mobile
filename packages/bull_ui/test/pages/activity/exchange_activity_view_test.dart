import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('exchange orders use the shared history row and export action', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final taps = <String>[];
    final now = DateTime.now();
    await tester.pumpWidget(
      wrapWithTheme(
        TransactionHistoryView(
          title: 'Transactions',
          exportLabel: 'Export CSV',
          loadingMessage: 'Loading transactions…',
          pendingLabel: 'Pending',
          todayLabel: 'Today',
          yesterdayLabel: 'Yesterday',
          emptyMessage: 'No transactions yet.',
          filters: [
            TransactionHistoryFilterData(
              title: 'Buy',
              isSelected: true,
              onTap: () => taps.add('buy'),
            ),
          ],
          itemsByDay: {
            DateTime(now.year, now.month, now.day).millisecondsSinceEpoch: [
              (context) => TransactionHistoryRowData(
                key: const ValueKey('demo-order'),
                direction: .exchange,
                networkLabel: 'Purchase order',
                networkColor: context.bull.border,
                amount: const BullText('150,000 sats'),
                status: const TransactionHistoryStatusData('Completed'),
                onTap: () => taps.add('order'),
              ),
            ],
          },
          onBack: () => taps.add('back'),
          onExport: () => taps.add('export'),
          onRefresh: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final buy = find.bySemanticsLabel('Buy');
    expect(
      tester.getSemantics(buy),
      isSemantics(label: 'Buy', isButton: true, isSelected: true),
    );
    await tester.tap(buy);
    await tester.tap(find.text('Purchase order'));
    await tester.tap(find.byTooltip('Export CSV'));
    expect(taps, ['buy', 'order', 'export']);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    semantics.dispose();
  });
}
