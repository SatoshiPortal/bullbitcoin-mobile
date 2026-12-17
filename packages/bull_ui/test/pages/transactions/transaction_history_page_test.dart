import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Size;

void main() {
  testWidgets('flat activity exposes row, filter and non-gesture refresh', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    var filters = 0;
    var opens = 0;
    var refreshes = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: .sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => false,
          child: TransactionHistoryPage(
            title: 'Activity',
            filterLabel: 'Filters',
            loadingMessage: 'Loading transactions…',
            pendingLabel: 'Pending',
            todayLabel: 'Today',
            yesterdayLabel: 'Yesterday',
            emptyMessage: 'No matches',
            empty: (
              title: 'No activity yet',
              description: 'Activity appears here',
              receiveLabel: 'Receive',
              buyLabel: 'Buy Bitcoin',
              onReceive: () {},
              onBuy: () {},
            ),
            hasActivity: true,
            isFilterActive: true,
            itemsByDay: {
              DateTime(now.year, now.month, now.day).millisecondsSinceEpoch: [
                (context) => TransactionHistoryRow(
                  TransactionHistoryRowData(
                    key: const ValueKey('activity-row'),
                    direction: .outgoing,
                    networkColor: context.bull.onTertiary,
                    networkLabel: 'Bitcoin',
                    signedSats: 75000,
                    status: const TransactionHistoryStatusData(
                      '7:08 PM',
                      stateLabel: 'Confirmed',
                    ),
                    onTap: () => opens++,
                  ),
                  flatTitle: 'Sent',
                  flatSubtitle: 'Bitcoin · 7:08 PM',
                ),
              ],
            },
            onBack: () {},
            onFilter: () => filters++,
            onRefresh: () async => refreshes++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ACTIVITY'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('−75,000 sats'), findsOneWidget);
    final filter = find.bySemanticsLabel('Filters');
    expect(
      tester.getSemantics(filter).flagsCollection.isSelected.toBoolOrNull(),
      isTrue,
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    tester.semantics.tap(find.semantics.byLabel('Filters'));
    final row = find.semantics.byLabel(RegExp(r'Sent[\s\S]*Confirmed'));
    expect(row, findsOne);
    tester.semantics.tap(row);
    expect((filters, opens), (1, 1));

    final action = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Refresh'),
    );
    final refresh = find.semantics.byPredicate(
      (node) =>
          node.getSemanticsData().customSemanticsActionIds?.contains(action) ??
          false,
    );
    tester.semantics.performAction(
      refresh,
      SemanticsAction.customAction,
      args: action,
    );
    await tester.pumpAndSettle();
    expect(refreshes, 1);
  });
}
